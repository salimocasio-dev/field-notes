part of 'repaso_screen.dart';

extension _RepasoGameAreas on RepasoScreenState {
  TileLook _look(_ChoiceSnap c) =>
      c.dim ? TileLook.dim : (c.pre ? TileLook.waiting : TileLook.normal);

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
                child: NocheTouchSign(still: _still),
              ),
            ],
          ),
        )
      : child;

  Widget _choicePicture(_GameSnap snap, int i, Widget picture) {
    final c = snap.choices[i];
    return _signed(
      IgnorePointer(
        ignoring: c.pre,
        child: OptionTouch(
          index: i,
          onTouch: (k) {
            if (identical(snap.entry, session.entry)) session.touch(k);
          },
          child: NochePictureChoice(
            ring: choiceRing(c.ring),
            dim: c.dim
                ? ChoiceDim.unchosen
                : (c.pre ? ChoiceDim.whileSentence : ChoiceDim.none),
            check: c.check,
            cross: c.cross,
            // a picture's frame is drawn inside its box: it is the same size marked or not
            inside: true,
            child: picture,
          ),
        ),
      ),
      c.sign,
    );
  }

  // ¿Cuál?: the word's two dedicated single-word pictures, one above the other, at the largest whole scale that fits.
  // Never falls back to ScenePictures story crops (#10).
  _Area _cual(
    BuildContext context,
    _GameSnap snap,
    CualItem it,
    double width,
    double budget,
    double dpr,
    NocheMotionData motion,
    int startIdx,
  ) {
    final asset = it.asset;
    if (asset == null || !asset.isUsable) {
      return const _Area(SizedBox.shrink(), 0);
    }
    final kw = (width * dpr / RepasoScreenState._wordPictureSize).floor();
    final kh =
        ((budget - RepasoScreenState._gap) /
                2 *
                dpr /
                RepasoScreenState._wordPictureSize)
            .floor();
    final k = math.max(1, math.min(kw, kh));
    final side = RepasoScreenState._wordPictureSize * k / dpr;
    Widget pic(int i) {
      final c = snap.choices[i];
      final path = (c.right ? asset.yesAsset : asset.noAsset).trim();
      final picture = SizedBox.square(
        dimension: side,
        child: _scoredPicture(snap, path, k),
      );
      // each item's pictures are their own (a new picture is never an old one handed another pair)
      return NocheRiseIn(
        key: ValueKey('review_item_row_${startIdx + i}'),
        delay:
            ReviewMotion.itemRowsDelay +
            motion.stagger * math.min(startIdx + i, 4),
        child: KeyedSubtree(
          key: ValueKey((snap.entry, i)),
          child: _choicePicture(snap, i, picture),
        ),
      );
    }

    return _Area(
      Column(
        children: [
          if (snap.choices.length == 2) ...[
            pic(0),
            const SizedBox(height: RepasoScreenState._gap),
            pic(1),
          ],
        ],
      ),
      2 * side + RepasoScreenState._gap,
    );
  }

  // ¿Qué oyes?: three written tiles, each with its speaker when every tile has the word alone
  _Area _hear(
    _GameSnap snap,
    HearItem it,
    NocheMotionData motion,
    int startIdx,
  ) {
    final s = session;
    return _Area(
      Directionality(
        textDirection: _lang.uiTextDirection,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var k = 0; k < snap.choices.length; k++) ...[
              if (k > 0) const SizedBox(height: RepasoScreenState._gap),
              NocheRiseIn(
                key: ValueKey('review_item_row_${startIdx + k}'),
                delay:
                    ReviewMotion.itemRowsDelay +
                    motion.stagger * math.min(startIdx + k, 4),
                child: NocheWordTile(
                  word: snap.choices[k].label,
                  language: _lang,
                  expand: true,
                  look: _look(snap.choices[k]),
                  ring: choiceRing(snap.choices[k].ring),
                  check: snap.choices[k].check,
                  cross: snap.choices[k].cross,
                  sign: snap.choices[k].sign,
                  still: _still,
                  onTap: () => s.touch(k),
                  onSpeaker: snap.choices[k].clip == null
                      ? null
                      : () => s.touchSpeaker(k),
                ),
              ),
            ],
          ],
        ),
      ),
      3 * 56.0 + 2 * RepasoScreenState._gap,
    );
  }

  // ¿Qué significa?: the word shown and spoken alone, with three written English meanings
  _Area _meaning(
    BuildContext context,
    _GameSnap snap,
    MeaningItem it,
    double width,
    NocheMotionData motion,
    int startIdx,
  ) {
    final s = session;
    final promptStyle = _courseStyle(RepasoScreenState._meaningPromptStyle);
    final innerW = math.max(0.0, width - 2 * (16 + nocheLessonBorder));
    final promptTextH = _textH(
      context,
      it.word,
      promptStyle,
      innerW,
      textDirection: _lang.uiTextDirection,
    );
    // the badge of a word he added, above the word
    final badgeH = snap.added
        ? _textH(
                context,
                RepasoStrings.youAdded,
                AddedBadge.style,
                math.max(
                  0.0,
                  innerW - 2 * (AddedBadge.padX + AddedBadge.border),
                ),
              ) +
              2 * (AddedBadge.padY + AddedBadge.border) +
              8
        : 0.0;
    final promptH = badgeH + promptTextH + 2 * (14 + nocheLessonBorder);
    final promptWord = Text(
      it.word,
      textAlign: TextAlign.center,
      textDirection: _lang.uiTextDirection,
      locale: _lang.uiLocale,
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
            width: nocheLessonBorder,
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
    return _Area(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          prompt,
          const SizedBox(height: RepasoScreenState._gap),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var k = 0; k < snap.choices.length; k++) ...[
                  if (k > 0) const SizedBox(height: RepasoScreenState._gap),
                  NocheRiseIn(
                    key: ValueKey('review_item_row_${startIdx + 1 + k}'),
                    delay: delayFor(startIdx + 1 + k),
                    child: NocheWordTile(
                      word: snap.choices[k].label,
                      language: null,
                      expand: true,
                      reserveSignRoom: true,
                      look: _look(snap.choices[k]),
                      ring: choiceRing(snap.choices[k].ring),
                      check: snap.choices[k].check,
                      cross: snap.choices[k].cross,
                      sign: snap.choices[k].sign,
                      still: _still,
                      onTap: () => s.touch(k),
                      onSpeaker: null,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      promptH + RepasoScreenState._gap + 3 * 56.0 + 2 * RepasoScreenState._gap,
    );
  }

  /// How many rows of tiles Arma la frase's answer line has room for from the start: two, or more when the whole
  /// sentence with its check would take more at this width. It is known from the item before a tile is placed, so the
  /// line never grows and nothing under it moves.
  int _lineRows(BuildContext context, BuildItem it, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    final tileStyle = _courseStyle(RepasoScreenState._tileTextStyle);
    double tileWidth(String word) {
      final tp = TextPainter(
        text: TextSpan(text: word, style: tileStyle),
        textDirection: _lang.uiTextDirection,
        textScaler: scaler,
      )..layout();
      final w = tp.width + 2 * (16 + nocheLessonBorder);
      tp.dispose();
      return math.max(56.0, w);
    }

    var rows = 1;
    var used = 0.0;
    for (final w in [for (final x in it.order) tileWidth(x), nocheBadgeSize]) {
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
      text: TextSpan(
        text: 'x',
        style: _courseStyle(RepasoScreenState._tileTextStyle),
      ),
      textDirection: _lang.uiTextDirection,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final h = tp.height + 24;
    tp.dispose();
    return math.max(56.0, h);
  }

  // Arma la frase: an empty line with a baseline (no places: its tiles go onto it one after another from start to end
  // in the course's reading direction, and are green at once), the tiles in their mixed order under it; a tile put on
  // the line leaves an empty place of its size in the bank
  _Area _build(
    BuildContext context,
    _GameSnap snap,
    BuildItem it,
    double width,
  ) {
    final s = session;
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
            language: _lang,
            ring: choiceRing(snap.choices[k].ring),
            still: _still,
          ),
        SizedBox(
          key: const ValueKey('check-place'),
          width: nocheBadgeSize,
          height: nocheBadgeSize,
          child: done ? const NocheCheckBadge() : null,
        ),
      ],
    );
    return _Area(
      Directionality(
        textDirection: _lang.uiTextDirection,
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
                    language: _lang,
                    look: snap.choices[k].done
                        ? TileLook.empty
                        : _look(snap.choices[k]),
                    ring: choiceRing(snap.choices[k].ring),
                    cross: snap.choices[k].cross,
                    shake: snap.choices[k].shakes,
                    still: _still,
                    onTap: snap.choices[k].done ? null : () => s.touch(k),
                  ),
              ],
            ),
          ],
        ),
      ),
      NocheTileTray.lineHeight(rows, tileHeight: tileH) +
          24 +
          3 * 56.0 +
          2 * RepasoScreenState._gap,
    );
  }

  // Parejas: four sounds at the start, four words at the end; a found pair is green on both sides, with its number
  _Area _match(
    _GameSnap snap,
    MatchItem it,
    NocheMotionData motion,
    int startIdx,
  ) {
    final s = session;
    return _Area(
      Directionality(
        textDirection: _lang.uiTextDirection,
        child: Column(
          children: [
            for (var i = 0; i < snap.speakers.length; i++) ...[
              if (i > 0) const SizedBox(height: RepasoScreenState._gap),
              NocheRiseIn(
                key: ValueKey('review_item_row_${startIdx + i}'),
                delay:
                    ReviewMotion.itemRowsDelay +
                    motion.stagger * math.min(startIdx + i, 4),
                child: Row(
                  children: [
                    NocheSpeakerTile(
                      onTap: snap.speakers[i].done
                          ? null
                          : () => s.touchSpeaker(i),
                      label: 'Sound ${i + 1}',
                      ring: choiceRing(snap.speakers[i].ring),
                      check: snap.speakers[i].check,
                      cross: snap.speakers[i].cross,
                      number: snap.speakers[i].number,
                      playing: snap.selectedSpeaker == i,
                      still: _still,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: NocheWordTile(
                        word: snap.choices[i].label,
                        language: _lang,
                        expand: true,
                        ring: choiceRing(snap.choices[i].ring),
                        check: snap.choices[i].check,
                        cross: snap.choices[i].cross,
                        number: snap.choices[i].number,
                        shake: snap.choices[i].shakes,
                        still: _still,
                        onTap: snap.choices[i].done ? null : () => s.touch(i),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      4 * 56.0 + 3 * RepasoScreenState._gap,
    );
  }

  // ¿Dónde?: defensive guard against story-book screenshots (#10).
  _Area _where(
    BuildContext context,
    _GameSnap snap,
    WhereItem it,
    double width,
    double budget,
    double dpr,
  ) {
    if (snap.choices.isEmpty ||
        snap.choices.any((c) => !isDedicatedWordAssetPath(c.label))) {
      return const _Area(SizedBox.shrink(), 0);
    }
    final n = snap.choices.length;
    final k = math.max(
      1,
      whereScaleFor(n: n, width: width, height: budget, dpr: dpr),
    );
    return _Area(
      Column(
        children: [
          for (var i = 0; i < n; i++) ...[
            if (i > 0) const SizedBox(height: whereGap),
            KeyedSubtree(
              key: ValueKey((snap.entry, i)),
              child: _choicePicture(
                snap,
                i,
                BookImage(provider: _book(snap.choices[i].label), k: k),
              ),
            ),
          ],
        ],
      ),
      n * bookPictureHeight * k / dpr + (n - 1) * whereGap,
    );
  }

  // Dilo: the speaking prompt card (target word + sentence with target word highlighted), NocheMic, status, and heard.
  _Area _say(BuildContext context, _GameSnap snap, SayItem it, double width) {
    final s = session;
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
    const pillBorder = nocheLessonBorder;
    const calloutSpacing = 8.0;
    const calloutRunSpacing = 4.0;
    final innerW = math.max(0.0, width - 2 * (16 + nocheLessonBorder));
    final labelSize = _textSize(
      context,
      RepasoStrings.sayTargetWord,
      RepasoScreenState._sayLabelStyle,
      innerW,
    );
    final pillTextMaxW = math.max(0.0, innerW - 2 * (pillPadX + pillBorder));
    final pillStyle = _courseStyle(RepasoScreenState._sayPillStyle);
    final pillTextSize = _textSize(
      context,
      it.word,
      pillStyle,
      pillTextMaxW,
      textDirection: _lang.uiTextDirection,
    );
    final pillW = pillTextSize.width + 2 * (pillPadX + pillBorder);
    final pillH = pillTextSize.height + 2 * (pillPadY + pillBorder);
    final fitsOneLine =
        labelSize.width + calloutSpacing + pillW <= innerW + 0.01;
    final calloutH = fitsOneLine
        ? math.max(labelSize.height, pillH)
        : labelSize.height + calloutRunSpacing + pillH;
    // a word with no sentence is not written twice
    final sentenceH = it.wordAlone
        ? 0.0
        : 12 +
              _textH(
                context,
                it.line.text,
                _courseStyle(RepasoScreenState._saySentenceStyle),
                innerW,
                textDirection: _lang.uiTextDirection,
              );
    final cardH = 2 * (16 + nocheLessonBorder) + calloutH + sentenceH;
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
    final micWordStyle = NocheType.forScript(
      NocheType.buttonStrong,
      _lang.script,
    );
    final micWordH =
        (micWordStyle.fontSize ?? 14) * (micWordStyle.height ?? 1.0);
    final micH = NocheMic.discSize + 12 + micWordH;
    return _Area(
      Column(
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
                width: nocheLessonBorder,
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
                    Text(
                      RepasoStrings.sayTargetWord,
                      style: RepasoScreenState._sayLabelStyle,
                    ),
                    Container(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: pillPadX,
                        vertical: pillPadY,
                      ),
                      decoration: BoxDecoration(
                        color: NocheColors.litSentence,
                        borderRadius: BorderRadius.circular(
                          NocheSize.chipRadius,
                        ),
                        border: Border.all(
                          color: NocheColors.listening,
                          width: pillBorder,
                        ),
                      ),
                      child: Text(
                        it.word,
                        textDirection: _lang.uiTextDirection,
                        locale: _lang.uiLocale,
                        style: pillStyle,
                      ),
                    ),
                  ],
                ),
                if (!it.wordAlone) ...[
                  const SizedBox(height: 12),
                  KeyedSubtree(
                    key: const ValueKey('say-sentence'),
                    child: _litText(
                      it.line.text,
                      it.word,
                      style: RepasoScreenState._saySentenceStyle,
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
            micWords: _lang.micWords,
            script: _lang.script,
            textDirection: _lang.uiTextDirection,
            locale: _lang.uiLocale,
            a11yWords: _lang.a11yWords,
            level: micLevel,
            onPressed: snap.mic == MicState.ready ? s.pressMic : null,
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
      ),
      cardH + 24 + micH + 8 + 24 + 28,
    );
  }
}
