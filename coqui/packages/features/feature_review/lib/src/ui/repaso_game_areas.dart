import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show LanguageLayout;
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/repaso_session.dart' show MicState;
import 'package:feature_review/src/logic/word_picture.dart';
import 'package:feature_review/src/motion.dart';
import 'package:feature_review/src/ui/book_image.dart';
import 'package:feature_review/src/ui/lesson_parts.dart'
    show OptionTouch, choiceRing;
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:feature_review/src/ui/repaso_added.dart' show AddedBadge;
import 'package:feature_review/src/ui/repaso_layout.dart';
import 'package:feature_review/src/ui/repaso_snapshot.dart';
import 'package:feature_review/src/ui/repaso_text.dart';
import 'package:feature_review/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The answer area for the current item, rendered from the captured game state.
class RepasoGameArea extends StatelessWidget {
  const RepasoGameArea({
    super.key,
    required this.snap,
    required this.language,
    required this.still,
    required this.motion,
    required this.startIdx,
    required this.width,
    required this.budget,
    required this.sideBySide,
    required this.onChoice,
    required this.onPictureChoice,
    required this.onSpeaker,
    required this.onMic,
    required this.bookProvider,
    required this.onPictureResolved,
  });

  final GameSnap snap;
  final Language language;
  final bool still;
  final NocheMotionData motion;
  final int startIdx;
  final double width;
  final double budget;
  final bool sideBySide;
  final ValueChanged<int> onChoice;
  final void Function(QueueEntry entry, int index) onPictureChoice;
  final ValueChanged<int> onSpeaker;
  final VoidCallback onMic;
  final ImageProvider Function(String path) bookProvider;
  final void Function(QueueEntry entry, String path, bool ok) onPictureResolved;

  static final TextStyle _tileTextStyle = NocheType.row.copyWith(
    color: NocheColors.text,
  );
  static final TextStyle _sayLabelStyle = NocheType.body.copyWith(
    color: NocheColors.lessonLabel,
  );
  static final TextStyle _sayPillStyle = NocheType.rowTitle.copyWith(
    color: NocheColors.text,
  );
  static final TextStyle _saySentenceStyle = NocheType.transcriptNow.copyWith(
    color: NocheColors.text,
  );
  static final TextStyle _meaningPromptStyle = NocheType.pageTitle.copyWith(
    color: NocheColors.text,
  );

  TextStyle _courseStyle(TextStyle style) =>
      NocheType.forScript(style, language.script);

  @override
  Widget build(BuildContext context) => switch (snap.item) {
    final CualItem item => _cual(item),
    HearItem() => _hear(),
    final MeaningItem item => _meaning(item),
    final BuildItem item => _buildSentence(context, item),
    MatchItem() => _match(),
    WhereItem() => _where(),
    final SayItem item => _say(item),
  };

  Widget _scoredPicture(String path, ImageProvider provider, Size size) {
    return BookImage(
      provider: provider,
      size: size,
      onResolved: (ok) => onPictureResolved(snap.entry, path, ok),
      showImage: snap.picturesReady,
    );
  }

  TileLook _look(ChoiceSnap c) => c.dim ? TileLook.dim : TileLook.normal;

  /// A picture of a picture game with the sign inside its bottom-end corner when it is the one to touch: 12 px from
  /// both edges, so that it never covers what the picture is about. Pictures stay unmirrored LTR.
  Widget _signed(Widget child, bool sign) => sign
      ? Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              child,
              PositionedDirectional(
                end: NocheTouchSign.pictureInset,
                bottom: NocheTouchSign.pictureInset,
                child: NocheTouchSign(still: still),
              ),
            ],
          ),
        )
      : child;

  Widget _choicePicture(int i, Widget picture) {
    final c = snap.choices[i];
    final ring = choiceRing(c.ring);
    final radius = BorderRadius.circular(NocheSize.cardRadius);
    final frameColor = switch (ring) {
      ChoiceRing.none => NocheColors.lessonBorder,
      ChoiceRing.right => NocheColors.right,
      ChoiceRing.wrong || ChoiceRing.selected => NocheColors.text,
    };
    return _signed(
      IgnorePointer(
        ignoring: c.pre,
        child: OptionTouch(
          index: i,
          onTouch: (k) => onPictureChoice(snap.entry, k),
          child: ClipPath(
            clipper: _PictureFrameClip(radius),
            child: NochePictureChoice(
              ring: ring,
              dim: c.dim ? ChoiceDim.unchosen : ChoiceDim.none,
              check: c.check,
              cross: c.cross,
              inside: true,
              child: AnimatedContainer(
                duration: motion.quick,
                curve: motion.enter,
                color: NocheColors.lessonPanel,
                // Draw the curved sections of the inside frame as well as its straight edges.
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: frameColor,
                    width: ring == ChoiceRing.none
                        ? NocheLessonFrame.border
                        : 3,
                  ),
                ),
                child: picture,
              ),
            ),
          ),
        ),
      ),
      c.sign,
    );
  }

  Widget _pictureChoices(List<Widget> pictures, double gap) => Flex(
    direction: sideBySide ? Axis.horizontal : Axis.vertical,
    mainAxisAlignment: MainAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < pictures.length; i++) ...[
        if (i > 0) SizedBox(width: gap, height: gap),
        pictures[i],
      ],
    ],
  );

  // ¿Cuál?: the word's two dedicated single-word pictures in square slots.
  // Never falls back to ScenePictures story crops (#10).
  Widget _cual(CualItem it) {
    final asset = it.asset;
    if (asset == null || !asset.isUsable) {
      return const SizedBox.shrink();
    }
    final yesPath = asset.yesAsset.trim();
    final noPath = asset.noAsset.trim();
    final yesProvider = snap.pictureProviders[yesPath];
    final noProvider = snap.pictureProviders[noPath];
    if (yesProvider == null || noProvider == null) {
      return const SizedBox.shrink();
    }
    final size = Size.square(
      pictureChoiceWidth(
        count: 2,
        width: width,
        height: budget,
        gap: repasoGap,
        aspectRatio: 1,
        sideBySide: sideBySide,
      ),
    );
    Widget pic(int i) {
      final (path, provider) = snap.choices[i].right
          ? (yesPath, yesProvider)
          : (noPath, noProvider);
      final picture = _scoredPicture(path, provider, size);
      // each item's pictures are their own (a new picture is never an old one handed another pair)
      return NocheRiseIn(
        key: ValueKey('review_item_row_${startIdx + i}'),
        animate: false,
        child: KeyedSubtree(
          key: ValueKey((snap.entry, i)),
          child: _choicePicture(i, picture),
        ),
      );
    }

    return _pictureChoices([
      for (var i = 0; i < snap.choices.length; i++) pic(i),
    ], repasoGap);
  }

  // ¿Qué oyes?: three written tiles, each with its speaker when every tile has the word alone
  Widget _hear() {
    return Directionality(
      textDirection: language.uiTextDirection,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var k = 0; k < snap.choices.length; k++) ...[
            if (k > 0) const SizedBox(height: repasoGap),
            NocheRiseIn(
              key: ValueKey('review_item_row_${startIdx + k}'),
              animate: false,
              child: NocheWordTile(
                word: snap.choices[k].label,
                textDirection: language.uiTextDirection,
                script: language.script,
                locale: language.uiLocale,
                expand: true,
                look: _look(snap.choices[k]),
                ring: choiceRing(snap.choices[k].ring),
                check: snap.choices[k].check,
                cross: snap.choices[k].cross,
                sign: snap.choices[k].sign,
                still: still,
                onTap: () => onChoice(k),
                onSpeaker: snap.choices[k].clip == null
                    ? null
                    : () => onSpeaker(k),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ¿Qué significa?: the word shown and spoken alone, with three written English meanings
  Widget _meaning(MeaningItem it) {
    final promptStyle = _courseStyle(_meaningPromptStyle);
    final promptWord = Text(
      it.word,
      textAlign: TextAlign.center,
      textDirection: language.uiTextDirection,
      locale: language.uiLocale,
      style: promptStyle,
    );
    Duration delayFor(int idx) =>
        ReviewMotion.itemRowsDelay + motion.stagger * math.min(idx, 4);
    final prompt = NocheRiseIn(
      key: ValueKey('review_item_row_$startIdx'),
      delay: delayFor(startIdx),
      child: Container(
        key: const ValueKey('meaning-prompt'),
        width: double.infinity,
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        decoration: BoxDecoration(
          color: NocheColors.lessonPanel,
          borderRadius: BorderRadius.circular(NocheSize.cardRadius),
          border: Border.all(
            color: NocheColors.lessonBorder,
            width: NocheLessonFrame.border,
          ),
        ),
        child: snap.added
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AddedBadge(),
                  const SizedBox(height: 8),
                  promptWord,
                ],
              )
            : promptWord,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        prompt,
        const SizedBox(height: repasoGap),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var k = 0; k < snap.choices.length; k++) ...[
                if (k > 0) const SizedBox(height: repasoGap),
                NocheRiseIn(
                  key: ValueKey('review_item_row_${startIdx + 1 + k}'),
                  animate: false,
                  child: NocheWordTile(
                    word: snap.choices[k].label,
                    expand: true,
                    reserveSignRoom: true,
                    look: _look(snap.choices[k]),
                    ring: choiceRing(snap.choices[k].ring),
                    check: snap.choices[k].check,
                    cross: snap.choices[k].cross,
                    sign: snap.choices[k].sign,
                    still: still,
                    onTap: () => onChoice(k),
                    onSpeaker: null,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// How many rows of tiles Arma la frase's answer line has room for from the start: two, or more when the whole
  /// sentence with its check would take more at this width. It is known from the item before a tile is placed, so the
  /// line never grows and nothing under it moves.
  int _lineRows(BuildContext context, BuildItem it, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    final tileStyle = _courseStyle(_tileTextStyle);
    double tileWidth(String word) {
      final tp = TextPainter(
        text: TextSpan(text: word, style: tileStyle),
        textDirection: language.uiTextDirection,
        textScaler: scaler,
      )..layout();
      final w = tp.width + 2 * (16 + NocheLessonFrame.border);
      tp.dispose();
      return math.max(56.0, w);
    }

    var rows = 1;
    var used = 0.0;
    for (final w in [for (final x in it.order) tileWidth(x), NocheBadge.size]) {
      if (used == 0) {
        used = w;
      } else if (used + 8 + w <= width + .01) {
        used += 8 + w;
      } else {
        rows++;
        used = w;
      }
    }
    return math.max(2, rows);
  }

  /// The height of a word tile at this text size: 56, or more when the word's line is taller than that.
  double _tileHeight(BuildContext context) {
    final tp = TextPainter(
      text: TextSpan(text: 'x', style: _courseStyle(_tileTextStyle)),
      textDirection: language.uiTextDirection,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final h = tp.height + 24;
    tp.dispose();
    return math.max(56.0, h);
  }

  // Arma la frase: an empty line with a baseline (no places: its tiles go onto it one after another from start to end
  // in the course's reading direction, and are green at once), the tiles in their mixed order under it; a tile put on
  // the line leaves an empty place of its size in the bank
  Widget _buildSentence(BuildContext context, BuildItem it) {
    final done = snap.showText;
    final rows = _lineRows(context, it, width);
    final tileH = _tileHeight(context);
    final line = NocheTileTray(
      key: const ValueKey('answer-line'),
      line: true,
      lineRows: rows,
      lineTileHeight: tileH,
      children: [
        for (final k in snap.placed)
          NocheWordTile(
            word: snap.choices[k].label,
            textDirection: language.uiTextDirection,
            script: language.script,
            locale: language.uiLocale,
            ring: choiceRing(snap.choices[k].ring),
            still: still,
          ),
        SizedBox(
          key: const ValueKey('check-place'),
          width: NocheBadge.size,
          height: NocheBadge.size,
          child: done ? const NocheCheckBadge() : null,
        ),
      ],
    );
    return Directionality(
      textDirection: language.uiTextDirection,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          line,
          const SizedBox(height: 24),
          NocheTileTray(
            children: [
              for (var k = 0; k < snap.choices.length; k++)
                NocheWordTile(
                  word: snap.choices[k].label,
                  textDirection: language.uiTextDirection,
                  script: language.script,
                  locale: language.uiLocale,
                  look: snap.choices[k].done
                      ? TileLook.empty
                      : _look(snap.choices[k]),
                  ring: choiceRing(snap.choices[k].ring),
                  cross: snap.choices[k].cross,
                  still: still,
                  onTap: snap.choices[k].done ? null : () => onChoice(k),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // Parejas: four sounds at the start, four words at the end; a found pair is green on both sides, with its number
  Widget _match() {
    return Directionality(
      textDirection: language.uiTextDirection,
      child: Column(
        children: [
          for (var i = 0; i < snap.speakers.length; i++) ...[
            if (i > 0) const SizedBox(height: repasoGap),
            NocheRiseIn(
              key: ValueKey('review_item_row_${startIdx + i}'),
              animate: false,
              child: Row(
                children: [
                  NocheSpeakerTile(
                    onTap: snap.speakers[i].done ? null : () => onSpeaker(i),
                    label: 'Sound ${i + 1}',
                    ring: choiceRing(snap.speakers[i].ring),
                    check: snap.speakers[i].check,
                    cross: snap.speakers[i].cross,
                    number: snap.speakers[i].number,
                    playing: snap.selectedSpeaker == i,
                    still: still,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: NocheWordTile(
                      word: snap.choices[i].label,
                      textDirection: language.uiTextDirection,
                      script: language.script,
                      locale: language.uiLocale,
                      expand: true,
                      ring: choiceRing(snap.choices[i].ring),
                      check: snap.choices[i].check,
                      cross: snap.choices[i].cross,
                      number: snap.choices[i].number,
                      still: still,
                      onTap: snap.choices[i].done ? null : () => onChoice(i),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ¿Dónde?: defensive guard against story-book screenshots (#10).
  Widget _where() {
    if (snap.choices.isEmpty ||
        snap.choices.any((c) => !isDedicatedWordAssetPath(c.label))) {
      return const SizedBox.shrink();
    }
    final n = snap.choices.length;
    final pictureWidth = pictureChoiceWidth(
      count: n,
      width: width,
      height: budget,
      gap: whereGap,
      aspectRatio: wherePictureAspectRatio,
      sideBySide: sideBySide,
    );
    final size = Size(pictureWidth, pictureWidth / wherePictureAspectRatio);
    return _pictureChoices([
      for (var i = 0; i < n; i++)
        KeyedSubtree(
          key: ValueKey((snap.entry, i)),
          child: _choicePicture(
            i,
            BookImage(
              provider: bookProvider(snap.choices[i].label),
              size: size,
            ),
          ),
        ),
    ], whereGap);
  }

  // Dilo: the speaking prompt card (target word + sentence with target word highlighted), NocheMic, status, and heard.
  Widget _say(SayItem it) {
    final status = switch (snap.mic) {
      MicState.listening => RepasoStrings.listening,
      MicState.ready when snap.notHeard => RepasoStrings.tryAgain,
      _ => '',
    };
    final heardLine = (snap.notHeard || snap.heardRight)
        ? (snap.heard.isEmpty
              ? RepasoStrings.nothingHeard
              : RepasoStrings.heard(snap.heard))
        : '';
    Widget statusBox(String text) => SizedBox(
      height: 24,
      child: Center(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: NocheType.body.copyWith(color: NocheColors.lessonLabel),
        ),
      ),
    );
    Widget heardBox(String text, {Widget? lead, Color? color}) => SizedBox(
      height: 28,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (lead != null) ...[lead, const SizedBox(width: 8)],
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: NocheType.bodyLarge.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
    const pillPadX = 12.0;
    const pillPadY = 4.0;
    const pillBorder = NocheLessonFrame.border;
    const calloutSpacing = 8.0;
    const calloutRunSpacing = 4.0;
    final micState = switch (snap.mic) {
      MicState.dead => NocheMicState.theySpeak,
      MicState.ready =>
        snap.notHeard ? NocheMicState.notYet : NocheMicState.ready,
      MicState.listening => NocheMicState.listening,
      MicState.processing => NocheMicState.thinking,
      MicState.ok => NocheMicState.right,
      MicState.missed => NocheMicState.notYet,
    };
    final micLevel =
        (snap.mic == MicState.listening ||
            (snap.mic == MicState.dead && snap.sentencePlaying))
        ? 0.6
        : 0.0;
    final pillStyle = _courseStyle(_sayPillStyle);
    return Column(
      children: [
        Container(
          key: const ValueKey('say-prompt'),
          width: double.infinity,
          padding: const EdgeInsetsDirectional.all(16),
          decoration: BoxDecoration(
            color: NocheColors.lessonPanel,
            borderRadius: BorderRadius.circular(NocheSize.cardRadius),
            border: Border.all(
              color: NocheColors.lessonBorder,
              width: NocheLessonFrame.border,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Wrap(
                key: const ValueKey('say-target-word'),
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: calloutSpacing,
                runSpacing: calloutRunSpacing,
                children: [
                  Text(RepasoStrings.sayTargetWord, style: _sayLabelStyle),
                  Container(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: pillPadX,
                      vertical: pillPadY,
                    ),
                    decoration: BoxDecoration(
                      color: NocheColors.litSentence,
                      borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                      border: Border.all(
                        color: NocheColors.listening,
                        width: pillBorder,
                      ),
                    ),
                    child: Text(
                      it.word,
                      textDirection: language.uiTextDirection,
                      locale: language.uiLocale,
                      style: pillStyle,
                    ),
                  ),
                ],
              ),
              if (!it.wordAlone) ...[
                const SizedBox(height: 12),
                KeyedSubtree(
                  key: const ValueKey('say-sentence'),
                  child: repasoLitText(
                    it.line.text,
                    it.word,
                    language: language,
                    style: _saySentenceStyle,
                    underline: true,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        NocheMic.custom(
          state: micState,
          micWords: language.micWords,
          script: language.script,
          textDirection: language.uiTextDirection,
          locale: language.uiLocale,
          a11yWords: language.a11yWords,
          level: micLevel,
          onPressed: snap.mic == MicState.ready ? onMic : null,
          compactLabel: true,
          labelGap: 12,
        ),
        const SizedBox(height: 8),
        statusBox(status),
        heardBox(
          heardLine,
          color: snap.heardRight ? NocheColors.right : NocheColors.text,
          lead: snap.heardRight
              ? const NocheIcon(
                  NocheIcons.check,
                  size: 20,
                  strokeWidth: 3,
                  color: NocheColors.right,
                )
              : null,
        ),
      ],
    );
  }
}

/// Round off the four corners of the card while leaving room for its
/// expanding answer ring to paint beyond the card.
class _PictureFrameClip extends CustomClipper<Path> {
  const _PictureFrameClip(this.radius);

  final BorderRadius radius;

  @override
  Path getClip(Size size) {
    final card = Offset.zero & size;
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(card.inflate(size.longestSide))
      ..addRect(card)
      ..addRRect(radius.toRRect(card));
  }

  @override
  bool shouldReclip(_PictureFrameClip oldClipper) =>
      radius != oldClipper.radius;
}
