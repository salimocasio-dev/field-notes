import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/reader_model.dart';
import 'package:feature_library/src/reader_pagination.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

export 'package:feature_library/src/reader_word_bubble.dart'
    show ReaderWordBubble, ReaderWordBubbleOverlay, WordBubblePlacement;

class SelectedWord {
  const SelectedWord({
    required this.chapterIndex,
    required this.paragraphIndex,
    required this.charOffset,
    required this.token,
    required this.rectInViewport,
    required this.clipId,
    this.audioWord,
    this.meaning,
    this.meaningPending = false,
    this.sentence,
    this.opensSentence = false,
    this.avoidRect,
  });

  final int chapterIndex;
  final int paragraphIndex;
  final int charOffset;
  final String token;
  final Rect rectInViewport;
  final String? clipId;
  final String? audioWord;
  final String? meaning;
  final bool meaningPending;
  final String? sentence;
  final bool opensSentence;
  final Rect? avoidRect;

  SelectedWord copyWith({String? meaning, bool? meaningPending}) =>
      SelectedWord(
        chapterIndex: chapterIndex,
        paragraphIndex: paragraphIndex,
        charOffset: charOffset,
        token: token,
        rectInViewport: rectInViewport,
        clipId: clipId,
        audioWord: audioWord,
        meaning: meaning ?? this.meaning,
        meaningPending: meaningPending ?? this.meaningPending,
        sentence: sentence,
        opensSentence: opensSentence,
        avoidRect: avoidRect,
      );
}

class ReaderPageView extends StatelessWidget {
  const ReaderPageView({
    super.key,
    required this.document,
    required this.page,
    required this.settings,
    this.palette,
    required this.language,
    required this.earIndex,
    required this.activeSentenceId,
    required this.selectedWord,
    required this.viewportKey,
    required this.onWordTap,
  });

  final ReaderDocument document;
  final ReaderPage page;
  final ReaderSettings settings;
  final ReaderPalette? palette;
  final Language language;
  final ReaderEarIndex earIndex;
  final String? activeSentenceId;
  final SelectedWord? selectedWord;
  final GlobalKey viewportKey;
  final void Function(
    int chapterIndex,
    int paragraphIndex,
    int charOffset,
    String token,
    Rect rectInViewport, {
    Rect? avoidRect,
  })
  onWordTap;

  @override
  Widget build(BuildContext context) {
    final activePalette = palette ?? settings.palette;
    final chapter = document.chapters[page.chapterIndex];
    final hasLabel = chapter.label != null && chapter.label!.trim().isNotEmpty;
    final hasTitle = chapter.title.trim().isNotEmpty;
    final showHeader = page.isChapterStart && (hasLabel || hasTitle);
    final locale = Locale(language.code);
    final textDirection = language.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;

    return Directionality(
      textDirection: textDirection,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showHeader)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (hasLabel)
                      Text(
                        chapter.label!.toUpperCase(),
                        key: const Key('reader-chapter-label'),
                        textAlign: TextAlign.center,
                        textDirection: textDirection,
                        locale: locale,
                        style: chapterLabelStyleFor(
                          language,
                          activePalette.label,
                        ),
                      ),
                    if (hasLabel && hasTitle) const SizedBox(height: 8),
                    if (hasTitle)
                      Text(
                        chapter.title,
                        key: const Key('reader-chapter-title'),
                        textAlign: TextAlign.center,
                        textDirection: textDirection,
                        locale: locale,
                        style: chapterTitleStyleFor(
                          language,
                          activePalette.heading,
                        ),
                      ),
                    Container(
                      key: const Key('reader-chapter-rule'),
                      width: 32,
                      height: 1,
                      margin: const EdgeInsetsDirectional.only(
                        top: 20,
                        bottom: 24,
                      ),
                      color: activePalette.rule,
                    ),
                  ],
                ),
              ),
            for (final slice in page.slices)
              _buildSlice(
                context,
                chapter.paragraphs[slice.paragraphIndex],
                slice,
                activePalette,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlice(
    BuildContext context,
    ReaderParagraph paragraph,
    PageParagraphSlice slice,
    ReaderPalette activePalette,
  ) {
    final paragraphText = paragraph.text;

    if (slice.hasDropCap && slice.dropCapBesideEnd != null) {
      return _DropCapSlice(
        paragraph: paragraph,
        slice: slice,
        hasAudio: document.hasAudio,
        settings: settings,
        palette: activePalette,
        language: language,
        earIndex: earIndex,
        activeSentenceId: activeSentenceId,
        selectedWord: selectedWord,
        viewportKey: viewportKey,
        onWordTap: onWordTap,
      );
    }

    return _ReaderTextBlock(
      paragraph: paragraph,
      chapterIndex: slice.chapterIndex,
      paragraphIndex: slice.paragraphIndex,
      charStart: slice.charStart,
      charEnd: slice.charEnd,
      text: paragraphText.substring(slice.charStart, slice.charEnd),
      hasIndent: slice.hasIndent,
      hasAudio: document.hasAudio,
      settings: settings,
      palette: activePalette,
      language: language,
      earIndex: earIndex,
      activeSentenceId: activeSentenceId,
      selectedWord: selectedWord,
      viewportKey: viewportKey,
      onWordTap: onWordTap,
    );
  }
}

class _DropCapSlice extends StatefulWidget {
  const _DropCapSlice({
    required this.paragraph,
    required this.slice,
    required this.hasAudio,
    required this.settings,
    required this.palette,
    required this.language,
    required this.earIndex,
    required this.activeSentenceId,
    required this.selectedWord,
    required this.viewportKey,
    required this.onWordTap,
  });

  final ReaderParagraph paragraph;
  final PageParagraphSlice slice;
  final bool hasAudio;
  final ReaderSettings settings;
  final ReaderPalette palette;
  final Language language;
  final ReaderEarIndex earIndex;
  final String? activeSentenceId;
  final SelectedWord? selectedWord;
  final GlobalKey viewportKey;
  final void Function(
    int chapterIndex,
    int paragraphIndex,
    int charOffset,
    String token,
    Rect rectInViewport, {
    Rect? avoidRect,
  })
  onWordTap;

  @override
  State<_DropCapSlice> createState() => _DropCapSliceState();
}

class _DropCapSliceState extends State<_DropCapSlice>
    with TickerProviderStateMixin {
  final _dropCapKey = GlobalKey();
  final _besideBlockKey = GlobalKey<_ReaderTextBlockState>();

  late final AnimationController _wordController = AnimationController(
    vsync: this,
    value: 1.0,
  );
  bool _currentSelected = false;
  bool _outgoingSelected = false;
  double _outgoingWordStartAlpha = 0.0;

  late final AnimationController _underlineController = AnimationController(
    vsync: this,
    value: widget.settings.underlineWords ? 1.0 : 0.0,
  );

  bool _isSelectedFor(SelectedWord? sel) =>
      sel != null &&
      sel.chapterIndex == widget.slice.chapterIndex &&
      sel.paragraphIndex == widget.slice.paragraphIndex &&
      sel.charOffset == 0;

  @override
  void initState() {
    super.initState();
    _currentSelected = _isSelectedFor(widget.selectedWord);
    _wordController.value = _currentSelected ? 1.0 : 0.0;
  }

  @override
  void didUpdateWidget(_DropCapSlice oldWidget) {
    super.didUpdateWidget(oldWidget);
    final motion = NocheMotion.of(context);
    final nextSelected = _isSelectedFor(widget.selectedWord);
    if (nextSelected != _currentSelected) {
      final prevAlpha = _currentSelected
          ? motion.enter.transform(_wordController.value)
          : 0.0;
      _outgoingSelected = _currentSelected;
      _outgoingWordStartAlpha = prevAlpha;
      _currentSelected = nextSelected;
      _wordController.duration = motion.quick;
      _wordController.forward(from: 0.0);
    }

    if (oldWidget.settings.underlineWords != widget.settings.underlineWords) {
      _underlineController.animateTo(
        widget.settings.underlineWords ? 1.0 : 0.0,
        duration: motion.quick,
        curve: motion.enter,
      );
    }
  }

  @override
  void dispose() {
    _wordController.dispose();
    _underlineController.dispose();
    super.dispose();
  }

  Rect? _dropCapRectInViewport() {
    final ctx = _dropCapKey.currentContext;
    if (ctx == null) return null;
    return _contextRectInViewport(ctx, widget.viewportKey);
  }

  void _handleDropCapTap(String firstToken) {
    final dropCapRect = _dropCapRectInViewport();
    final besideFirstRect = _besideBlockKey.currentState?.rectForFullOffset(0);
    final Rect? unionRect;
    if (dropCapRect != null && besideFirstRect != null) {
      unionRect = dropCapRect.expandToInclude(besideFirstRect);
    } else {
      unionRect = dropCapRect ?? besideFirstRect;
    }
    if (unionRect == null) return;
    widget.onWordTap(
      widget.slice.chapterIndex,
      widget.slice.paragraphIndex,
      0,
      firstToken,
      unionRect,
      avoidRect: dropCapRect,
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = Locale(widget.language.code);
    final paragraphText = widget.paragraph.text;
    final firstEnd = firstGraphemeEnd(paragraphText)
        .clamp(1, widget.slice.charEnd);
    final besideEnd = widget.slice.dropCapBesideEnd!.clamp(
      firstEnd,
      widget.slice.charEnd,
    );
    final firstChar = paragraphText.substring(0, firstEnd);
    final besideText = paragraphText.substring(firstEnd, besideEnd);
    final restText = besideEnd < widget.slice.charEnd
        ? paragraphText.substring(besideEnd, widget.slice.charEnd)
        : '';
    final tokens = widget.language.tokens(paragraphText);
    final firstToken = tokens.isNotEmpty && tokens.first.start == 0
        ? tokens.first.text
        : firstChar;
    final mark = tokens.isNotEmpty && tokens.first.start == 0
        ? widget.earIndex.markForTokenAt(tokens, 0)
        : widget.earIndex.markFor(firstToken);
    final motion = NocheMotion.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _handleDropCapTap(firstToken),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  top: 4,
                  end: dropCapEndGap,
                ),
                child: AnimatedBuilder(
                  animation: Listenable.merge([
                    _wordController,
                    _underlineController,
                  ]),
                  builder: (context, _) {
                    final wordT = motion.enter.transform(_wordController.value);
                    final selectionAlpha = _currentSelected
                        ? wordT
                        : (_outgoingSelected
                              ? _outgoingWordStartAlpha * (1.0 - wordT)
                              : 0.0);
                    final textColor = Color.lerp(
                      widget.palette.heading,
                      widget.palette.ground,
                      selectionAlpha,
                    )!;
                    return CustomPaint(
                      key: _dropCapKey,
                      painter: _DropCapDecorator(
                        palette: widget.palette,
                        mark: mark,
                        selectionAlpha: selectionAlpha,
                        underlineVisibility: _underlineController.value,
                      ),
                      child: Text(
                        firstChar,
                        locale: locale,
                        style: dropCapStyleFor(
                          widget.settings,
                          widget.language,
                          textColor,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            Expanded(
              child: _ReaderTextBlock(
                key: _besideBlockKey,
                paragraph: widget.paragraph,
                chapterIndex: widget.slice.chapterIndex,
                paragraphIndex: widget.slice.paragraphIndex,
                charStart: firstEnd,
                charEnd: besideEnd,
                text: besideText,
                hasIndent: false,
                hasAudio: widget.hasAudio,
                settings: widget.settings,
                palette: widget.palette,
                language: widget.language,
                earIndex: widget.earIndex,
                activeSentenceId: widget.activeSentenceId,
                selectedWord: widget.selectedWord,
                viewportKey: widget.viewportKey,
                onWordTap: (c, p, offset, token, rect, {avoidRect}) {
                  final dropCapRect = _dropCapRectInViewport();
                  final effectiveRect = offset == 0 && dropCapRect != null
                      ? rect.expandToInclude(dropCapRect)
                      : rect;
                  widget.onWordTap(
                    c,
                    p,
                    offset,
                    token,
                    effectiveRect,
                    avoidRect: dropCapRect ?? avoidRect,
                  );
                },
              ),
            ),
          ],
        ),
        if (restText.isNotEmpty)
          _ReaderTextBlock(
            paragraph: widget.paragraph,
            chapterIndex: widget.slice.chapterIndex,
            paragraphIndex: widget.slice.paragraphIndex,
            charStart: besideEnd,
            charEnd: widget.slice.charEnd,
            text: restText,
            hasIndent: false,
            hasAudio: widget.hasAudio,
            settings: widget.settings,
            palette: widget.palette,
            language: widget.language,
            earIndex: widget.earIndex,
            activeSentenceId: widget.activeSentenceId,
            selectedWord: widget.selectedWord,
            viewportKey: widget.viewportKey,
            onWordTap: widget.onWordTap,
          ),
      ],
    );
  }
}

class _DropCapDecorator extends CustomPainter {
  const _DropCapDecorator({
    required this.palette,
    required this.mark,
    required this.selectionAlpha,
    required this.underlineVisibility,
  });

  final ReaderPalette palette;
  final WordMarkKind mark;
  final double selectionAlpha;
  final double underlineVisibility;

  @override
  void paint(Canvas canvas, Size size) {
    if (selectionAlpha > 0) {
      final selectedPaint = Paint()
        ..color = NocheColors.listening.withValues(
          alpha: NocheColors.listening.a * selectionAlpha,
        );
      final rect = Rect.fromLTWH(-4, 1, size.width + 8, size.height - 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        selectedPaint,
      );
    }

    final underlineAlpha = underlineVisibility * (1.0 - selectionAlpha);
    if (underlineAlpha <= 0.0 ||
        mark == WordMarkKind.none ||
        mark == WordMarkKind.known) {
      return;
    }

    final y = size.height - 2.0;
    if (mark == WordMarkKind.neverHeard) {
      final paint = Paint()
        ..color = NocheColors.listening.withValues(
          alpha: NocheColors.listening.a * underlineAlpha,
        )
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.butt;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    } else {
      final paint = Paint()
        ..color = palette.label.withValues(
          alpha: palette.label.a * underlineAlpha,
        )
        ..style = PaintingStyle.fill;
      var x = 0.0;
      while (x + 1.0 <= size.width) {
        final dotW = math.min(2.0, size.width - x);
        canvas.drawRect(Rect.fromLTWH(x, y - 1.0, dotW, 2.0), paint);
        x += 4.0;
      }
    }
  }

  @override
  bool shouldRepaint(_DropCapDecorator old) =>
      old.palette != palette ||
      old.mark != mark ||
      old.selectionAlpha != selectionAlpha ||
      old.underlineVisibility != underlineVisibility;
}

Rect? _contextRectInViewport(
  BuildContext targetContext,
  GlobalKey viewportKey,
) {
  final targetBox = targetContext.findRenderObject() as RenderBox?;
  final viewportBox =
      viewportKey.currentContext?.findRenderObject() as RenderBox?;
  if (targetBox == null || viewportBox == null) return null;
  final topLeft = targetBox.localToGlobal(Offset.zero, ancestor: viewportBox);
  return topLeft & targetBox.size;
}

class _ReaderTextBlock extends StatefulWidget {
  const _ReaderTextBlock({
    super.key,
    required this.paragraph,
    required this.chapterIndex,
    required this.paragraphIndex,
    required this.charStart,
    required this.charEnd,
    required this.text,
    required this.hasIndent,
    required this.hasAudio,
    required this.settings,
    this.palette,
    required this.language,
    required this.earIndex,
    required this.activeSentenceId,
    required this.selectedWord,
    required this.viewportKey,
    required this.onWordTap,
  });

  final ReaderParagraph paragraph;
  final int chapterIndex;
  final int paragraphIndex;
  final int charStart;
  final int charEnd;
  final String text;
  final bool hasIndent;
  final bool hasAudio;
  final ReaderSettings settings;
  final ReaderPalette? palette;
  final Language language;
  final ReaderEarIndex earIndex;
  final String? activeSentenceId;
  final SelectedWord? selectedWord;
  final GlobalKey viewportKey;
  final void Function(
    int chapterIndex,
    int paragraphIndex,
    int charOffset,
    String token,
    Rect rectInViewport, {
    Rect? avoidRect,
  })
  onWordTap;

  @override
  State<_ReaderTextBlock> createState() => _ReaderTextBlockState();
}

class _ReaderTextBlockState extends State<_ReaderTextBlock>
    with TickerProviderStateMixin {
  final _blockKey = GlobalKey();
  final _recognizers = <TapGestureRecognizer?>[];
  late List<WordToken> _tokens;
  late List<WordToken> _fullTokens;
  late List<WordToken> _paragraphTokens;
  late List<int> _paragraphTokenIndices;

  late final AnimationController _litController = AnimationController(
    vsync: this,
    value: 1.0,
  );
  String? _currentLitId;
  String? _outgoingLitId;
  double _outgoingLitStartAlpha = 0.0;

  late final AnimationController _wordController = AnimationController(
    vsync: this,
    value: 1.0,
  );
  int? _currentSelectedOffset;
  int? _outgoingSelectedOffset;
  double _outgoingWordStartAlpha = 0.0;

  late final AnimationController _underlineController = AnimationController(
    vsync: this,
    value: widget.settings.underlineWords ? 1.0 : 0.0,
  );

  String? _effectiveLitId({
    required bool hasAudio,
    required bool lightUpSentence,
    required String? activeSentenceId,
  }) => hasAudio && lightUpSentence ? activeSentenceId : null;

  int? _selectedOffsetForBlock(SelectedWord? sel) {
    if (sel == null) return null;
    if (sel.chapterIndex != widget.chapterIndex ||
        sel.paragraphIndex != widget.paragraphIndex) {
      return null;
    }
    return sel.charOffset;
  }

  @override
  void initState() {
    super.initState();
    _currentLitId = _effectiveLitId(
      hasAudio: widget.hasAudio,
      lightUpSentence: widget.settings.lightUpSentence,
      activeSentenceId: widget.activeSentenceId,
    );
    _currentSelectedOffset = _selectedOffsetForBlock(widget.selectedWord);
    _rebuildRecognizers();
  }

  @override
  void didUpdateWidget(_ReaderTextBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.language != widget.language ||
        oldWidget.charStart != widget.charStart ||
        oldWidget.paragraph != widget.paragraph ||
        oldWidget.earIndex != widget.earIndex) {
      _rebuildRecognizers();
    }

    final motion = NocheMotion.of(context);
    final newLit = _effectiveLitId(
      hasAudio: widget.hasAudio,
      lightUpSentence: widget.settings.lightUpSentence,
      activeSentenceId: widget.activeSentenceId,
    );
    if (newLit != _currentLitId) {
      final prevAlpha = _currentLitId == null
          ? 0.0
          : motion.enter.transform(_litController.value);
      _outgoingLitId = _currentLitId;
      _outgoingLitStartAlpha = prevAlpha;
      _currentLitId = newLit;
      _litController.duration = motion.quick;
      _litController.forward(from: 0.0);
    }

    final newWordOffset = _selectedOffsetForBlock(widget.selectedWord);
    if (newWordOffset != _currentSelectedOffset) {
      final prevAlpha = _currentSelectedOffset == null
          ? 0.0
          : motion.enter.transform(_wordController.value);
      _outgoingSelectedOffset = _currentSelectedOffset;
      _outgoingWordStartAlpha = prevAlpha;
      _currentSelectedOffset = newWordOffset;
      _wordController.duration = motion.quick;
      _wordController.forward(from: 0.0);
    }

    if (oldWidget.settings.underlineWords != widget.settings.underlineWords) {
      _underlineController.animateTo(
        widget.settings.underlineWords ? 1.0 : 0.0,
        duration: motion.quick,
        curve: motion.enter,
      );
    }
  }

  @override
  void dispose() {
    _litController.dispose();
    _wordController.dispose();
    _underlineController.dispose();
    for (final r in _recognizers) {
      r?.dispose();
    }
    super.dispose();
  }

  void _rebuildRecognizers() {
    for (final r in _recognizers) {
      r?.dispose();
    }
    _recognizers.clear();
    _tokens = widget.language.tokens(widget.text);
    _paragraphTokens = widget.language.tokens(widget.paragraph.text);
    _fullTokens = <WordToken>[];
    _paragraphTokenIndices = <int>[];
    var pIdx = 0;
    for (var i = 0; i < _tokens.length; i++) {
      final token = _tokens[i];
      final globalStart = widget.charStart + token.start;
      final globalEnd = widget.charStart + token.end;
      while (pIdx < _paragraphTokens.length &&
          _paragraphTokens[pIdx].end <= globalStart) {
        pIdx++;
      }
      final matchesParagraphToken =
          pIdx < _paragraphTokens.length &&
          globalStart >= _paragraphTokens[pIdx].start &&
          globalEnd <= _paragraphTokens[pIdx].end;
      final full = matchesParagraphToken
          ? _paragraphTokens[pIdx]
          : WordToken(token.text, globalStart, globalEnd);
      _fullTokens.add(full);
      _paragraphTokenIndices.add(matchesParagraphToken ? pIdx : -1);
      if (widget.earIndex.markFor(full.text) == WordMarkKind.none) {
        _recognizers.add(null);
      } else {
        final fullToken = full;
        _recognizers.add(
          TapGestureRecognizer()
            ..onTap = () => _handleTokenTap(token, fullToken),
        );
      }
    }
  }

  Rect? _rectForToken(WordToken token) {
    final box = _blockKey.currentContext?.findRenderObject() as RenderBox?;
    final viewportBox =
        widget.viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || viewportBox == null) return null;

    final span = _buildSpan(includeRecognizers: false);
    final indentWidth = widget.settings.bodyFontSize * 1.4;
    final textDirection = widget.language.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final tp = TextPainter(
      text: span,
      textDirection: textDirection,
      textAlign: TextAlign.start,
      locale: Locale(widget.language.code),
      textScaler: MediaQuery.textScalerOf(context),
    );
    if (widget.hasIndent) {
      tp.setPlaceholderDimensions([
        PlaceholderDimensions(
          size: Size(indentWidth, 1),
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
        ),
      ]);
    }
    tp.layout(maxWidth: box.size.width);

    final prefix = widget.hasIndent ? 1 : 0;
    final boxes = tp.getBoxesForSelection(
      TextSelection(
        baseOffset: prefix + token.start,
        extentOffset: prefix + token.end,
      ),
    );
    if (boxes.isEmpty) return null;
    var union = boxes.first.toRect();
    for (final b in boxes.skip(1)) {
      union = union.expandToInclude(b.toRect());
    }
    final topLeft = box.localToGlobal(union.topLeft, ancestor: viewportBox);
    return topLeft & union.size;
  }

  Rect? rectForFullOffset(int fullCharStart) {
    for (var i = 0; i < _fullTokens.length; i++) {
      if (_fullTokens[i].start == fullCharStart) {
        return _rectForToken(_tokens[i]);
      }
    }
    return null;
  }

  void _handleTokenTap(WordToken token, WordToken full) {
    final rect = _rectForToken(token);
    if (rect == null) return;
    widget.onWordTap(
      widget.chapterIndex,
      widget.paragraphIndex,
      full.start,
      full.text,
      rect,
    );
  }

  ({int start, int end})? _localRangeForSentence(String? sentenceId) {
    if (sentenceId == null) return null;
    for (final r in widget.paragraph.sentenceRanges) {
      if (r.sentence.id == sentenceId) {
        final s = math.max(r.start, widget.charStart) - widget.charStart;
        final e = math.min(r.end, widget.charEnd) - widget.charStart;
        return s < e ? (start: s, end: e) : null;
      }
    }
    return null;
  }

  TextSpan _buildSpan({
    required bool includeRecognizers,
    double currentLitAlpha = 1.0,
    double outgoingLitAlpha = 0.0,
    double currentWordAlpha = 1.0,
    double outgoingWordAlpha = 0.0,
  }) {
    final palette = widget.palette ?? widget.settings.palette;
    final bodyStyle = widget.settings.bodyStyle(widget.language, palette.body);
    final indentWidth = widget.settings.bodyFontSize * 1.4;

    final currentLitRange = currentLitAlpha > 0
        ? _localRangeForSentence(_currentLitId)
        : null;
    final outgoingLitRange =
        outgoingLitAlpha > 0 && _outgoingLitId != _currentLitId
        ? _localRangeForSentence(_outgoingLitId)
        : null;

    double litAlphaAt(int localOffset) {
      if (currentLitRange != null &&
          localOffset >= currentLitRange.start &&
          localOffset < currentLitRange.end) {
        return currentLitAlpha;
      }
      if (outgoingLitRange != null &&
          localOffset >= outgoingLitRange.start &&
          localOffset < outgoingLitRange.end) {
        return outgoingLitAlpha;
      }
      return 0.0;
    }

    double selectionAlphaFor(WordToken full) {
      if (_currentSelectedOffset != null &&
          full.start == _currentSelectedOffset) {
        return currentWordAlpha;
      }
      if (_outgoingSelectedOffset != null &&
          _outgoingSelectedOffset != _currentSelectedOffset &&
          full.start == _outgoingSelectedOffset) {
        return outgoingWordAlpha;
      }
      return 0.0;
    }

    final children = <InlineSpan>[];
    if (widget.hasIndent) {
      children.add(WidgetSpan(child: SizedBox(width: indentWidth, height: 1)));
    }

    void addGapText(int start, int end) {
      if (start >= end) return;
      final cuts = <int>{start, end};
      for (final r in [currentLitRange, outgoingLitRange]) {
        if (r == null) continue;
        if (r.start > start && r.start < end) cuts.add(r.start);
        if (r.end > start && r.end < end) cuts.add(r.end);
      }
      final sorted = cuts.toList()..sort();
      for (var i = 0; i < sorted.length - 1; i++) {
        final s = sorted[i];
        final e = sorted[i + 1];
        if (s >= e) continue;
        final alpha = litAlphaAt(s);
        final color = alpha > 0
            ? Color.lerp(palette.body, palette.litText, alpha)
            : null;
        children.add(
          TextSpan(
            text: widget.text.substring(s, e),
            style: color == null ? null : TextStyle(color: color),
          ),
        );
      }
    }

    var cursor = 0;
    for (var i = 0; i < _tokens.length; i++) {
      final token = _tokens[i];
      if (token.start > cursor) {
        addGapText(cursor, token.start);
      }
      final litAlpha = litAlphaAt(token.start);
      final selAlpha = selectionAlphaFor(_fullTokens[i]);
      final litColor = litAlpha > 0
          ? Color.lerp(palette.body, palette.litText, litAlpha)!
          : palette.body;
      final tokenColor = selAlpha > 0
          ? Color.lerp(litColor, palette.ground, selAlpha)!
          : litColor;
      children.add(
        TextSpan(
          text: token.text,
          style: (litAlpha > 0 || selAlpha > 0)
              ? TextStyle(color: tokenColor)
              : null,
          recognizer: includeRecognizers ? _recognizers[i] : null,
        ),
      );
      cursor = token.end;
    }
    if (cursor < widget.text.length) {
      addGapText(cursor, widget.text.length);
    }

    return TextSpan(style: bodyStyle, children: children);
  }

  @override
  Widget build(BuildContext context) {
    final textDirection = widget.language.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final locale = Locale(widget.language.code);
    final textScaler = MediaQuery.textScalerOf(context);
    final motion = NocheMotion.of(context);
    final activePalette = widget.palette ?? widget.settings.palette;

    return AnimatedBuilder(
      animation: Listenable.merge([
        _litController,
        _wordController,
        _underlineController,
      ]),
      builder: (context, _) {
        final litT = motion.enter.transform(_litController.value);
        final currentLitAlpha = _currentLitId != null ? litT : 0.0;
        final outgoingLitAlpha =
            (_outgoingLitId != null && _outgoingLitId != _currentLitId)
            ? _outgoingLitStartAlpha * (1.0 - litT)
            : 0.0;

        final wordT = motion.enter.transform(_wordController.value);
        final currentWordAlpha = _currentSelectedOffset != null ? wordT : 0.0;
        final outgoingWordAlpha =
            (_outgoingSelectedOffset != null &&
                _outgoingSelectedOffset != _currentSelectedOffset)
            ? _outgoingWordStartAlpha * (1.0 - wordT)
            : 0.0;

        final span = _buildSpan(
          includeRecognizers: true,
          currentLitAlpha: currentLitAlpha,
          outgoingLitAlpha: outgoingLitAlpha,
          currentWordAlpha: currentWordAlpha,
          outgoingWordAlpha: outgoingWordAlpha,
        );
        final paintSpan = _buildSpan(
          includeRecognizers: false,
          currentLitAlpha: currentLitAlpha,
          outgoingLitAlpha: outgoingLitAlpha,
          currentWordAlpha: currentWordAlpha,
          outgoingWordAlpha: outgoingWordAlpha,
        );

        return CustomPaint(
          painter: _ReaderTextDecorator(
            span: paintSpan,
            paragraph: widget.paragraph,
            charStart: widget.charStart,
            charEnd: widget.charEnd,
            text: widget.text,
            tokens: _tokens,
            fullTokens: _fullTokens,
            paragraphTokens: _paragraphTokens,
            paragraphTokenIndices: _paragraphTokenIndices,
            hasIndent: widget.hasIndent,
            indentWidth: widget.settings.bodyFontSize * 1.4,
            settings: widget.settings,
            palette: activePalette,
            underlineVisibility: _underlineController.value,
            language: widget.language,
            earIndex: widget.earIndex,
            currentLitId: _currentLitId,
            outgoingLitId: _outgoingLitId,
            currentLitAlpha: currentLitAlpha,
            outgoingLitAlpha: outgoingLitAlpha,
            currentSelectedOffset: _currentSelectedOffset,
            outgoingSelectedOffset: _outgoingSelectedOffset,
            currentWordAlpha: currentWordAlpha,
            outgoingWordAlpha: outgoingWordAlpha,
            textDirection: textDirection,
            locale: locale,
            textScaler: textScaler,
          ),
          child: Text.rich(
            span,
            key: _blockKey,
            textDirection: textDirection,
            textAlign: TextAlign.start,
            locale: locale,
          ),
        );
      },
    );
  }
}

class _ReaderTextDecorator extends CustomPainter {
  _ReaderTextDecorator({
    required this.span,
    required this.paragraph,
    required this.charStart,
    required this.charEnd,
    required this.text,
    required this.tokens,
    required this.fullTokens,
    required this.paragraphTokens,
    required this.paragraphTokenIndices,
    required this.hasIndent,
    required this.indentWidth,
    required this.settings,
    this.palette,
    this.underlineVisibility = 1.0,
    required this.language,
    required this.earIndex,
    required this.currentLitId,
    required this.outgoingLitId,
    required this.currentLitAlpha,
    required this.outgoingLitAlpha,
    required this.currentSelectedOffset,
    required this.outgoingSelectedOffset,
    required this.currentWordAlpha,
    required this.outgoingWordAlpha,
    required this.textDirection,
    required this.locale,
    required this.textScaler,
  });

  final TextSpan span;
  final ReaderParagraph paragraph;
  final int charStart;
  final int charEnd;
  final String text;
  final List<WordToken> tokens;
  final List<WordToken> fullTokens;
  final List<WordToken> paragraphTokens;
  final List<int> paragraphTokenIndices;
  final bool hasIndent;
  final double indentWidth;
  final ReaderSettings settings;
  final ReaderPalette? palette;
  final double underlineVisibility;
  final Language language;
  final ReaderEarIndex earIndex;
  final String? currentLitId;
  final String? outgoingLitId;
  final double currentLitAlpha;
  final double outgoingLitAlpha;
  final int? currentSelectedOffset;
  final int? outgoingSelectedOffset;
  final double currentWordAlpha;
  final double outgoingWordAlpha;
  final TextDirection textDirection;
  final Locale locale;
  final TextScaler textScaler;

  void _paintSentenceHighlight(
    Canvas canvas,
    TextPainter tp,
    int prefix,
    String sentenceId,
    double alpha,
    Color baseColor,
  ) {
    if (alpha <= 0) return;
    for (final r in paragraph.sentenceRanges) {
      if (r.sentence.id != sentenceId) continue;
      final overlapStart = math.max(r.start, charStart);
      final overlapEnd = math.min(r.end, charEnd);
      if (overlapStart >= overlapEnd) continue;
      final boxes = tp.getBoxesForSelection(
        TextSelection(
          baseOffset: prefix + (overlapStart - charStart),
          extentOffset: prefix + (overlapEnd - charStart),
        ),
      );
      final litPaint = Paint()
        ..color = baseColor.withValues(alpha: baseColor.a * alpha);
      for (final box in boxes) {
        final rect = Rect.fromLTWH(
          box.left - 3,
          box.top + 1,
          (box.right - box.left) + 6,
          (box.bottom - box.top) - 2,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(6)),
          litPaint,
        );
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final activePalette = palette ?? settings.palette;
    final prefix = hasIndent ? 1 : 0;
    final tp = TextPainter(
      text: span,
      textDirection: textDirection,
      textAlign: TextAlign.start,
      locale: locale,
      textScaler: textScaler,
    );
    if (hasIndent) {
      tp.setPlaceholderDimensions([
        PlaceholderDimensions(
          size: Size(indentWidth, 1),
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
        ),
      ]);
    }
    tp.layout(maxWidth: size.width);

    // 1. Lit active & outgoing sentence backgrounds.
    if (outgoingLitId != null &&
        outgoingLitId != currentLitId &&
        outgoingLitAlpha > 0) {
      _paintSentenceHighlight(
        canvas,
        tp,
        prefix,
        outgoingLitId!,
        outgoingLitAlpha,
        activePalette.lit,
      );
    }
    if (currentLitId != null && currentLitAlpha > 0) {
      _paintSentenceHighlight(
        canvas,
        tp,
        prefix,
        currentLitId!,
        currentLitAlpha,
        activePalette.lit,
      );
    }

    // 2. Underlines and selected word highlight.
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      final full = fullTokens[i];
      final double selectionAlpha;
      if (currentSelectedOffset != null &&
          full.start == currentSelectedOffset) {
        selectionAlpha = currentWordAlpha;
      } else if (outgoingSelectedOffset != null &&
          outgoingSelectedOffset != currentSelectedOffset &&
          full.start == outgoingSelectedOffset) {
        selectionAlpha = outgoingWordAlpha;
      } else {
        selectionAlpha = 0.0;
      }

      final boxes = tp.getBoxesForSelection(
        TextSelection(
          baseOffset: prefix + token.start,
          extentOffset: prefix + token.end,
        ),
      );
      if (boxes.isEmpty) continue;

      if (selectionAlpha > 0) {
        final selectedPaint = Paint()
          ..color = NocheColors.listening.withValues(
            alpha: NocheColors.listening.a * selectionAlpha,
          );
        for (final box in boxes) {
          final rect = Rect.fromLTWH(
            box.left - 4,
            box.top + 1,
            (box.right - box.left) + 8,
            (box.bottom - box.top) - 2,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(6)),
            selectedPaint,
          );
        }
      }

      final underlineAlpha = underlineVisibility * (1.0 - selectionAlpha);
      if (underlineAlpha <= 0.0) continue;

      final pIndex = paragraphTokenIndices[i];
      final mark = pIndex >= 0
          ? earIndex.markForTokenAt(paragraphTokens, pIndex)
          : earIndex.markForTokenAt(fullTokens, i);
      if (mark == WordMarkKind.none || mark == WordMarkKind.known) continue;

      final neverHeardPaint = Paint()
        ..color = NocheColors.listening.withValues(
          alpha: NocheColors.listening.a * underlineAlpha,
        )
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.butt;

      final learningPaint = Paint()
        ..color = activePalette.label.withValues(
          alpha: activePalette.label.a * underlineAlpha,
        )
        ..style = PaintingStyle.fill;

      for (final box in boxes) {
        final y = box.bottom - 2.0;
        if (mark == WordMarkKind.neverHeard) {
          canvas.drawLine(
            Offset(box.left, y),
            Offset(box.right, y),
            neverHeardPaint,
          );
        } else {
          // Dotted 2px underline in activePalette.label (2px dots every 4px).
          var x = box.left;
          while (x + 1.0 <= box.right) {
            final dotW = math.min(2.0, box.right - x);
            canvas.drawRect(
              Rect.fromLTWH(x, y - 1.0, dotW, 2.0),
              learningPaint,
            );
            x += 4.0;
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(_ReaderTextDecorator old) =>
      old.text != text ||
      old.charStart != charStart ||
      old.charEnd != charEnd ||
      old.hasIndent != hasIndent ||
      old.paragraph != paragraph ||
      old.language != language ||
      old.settings != settings ||
      (old.palette ?? old.settings.palette) != (palette ?? settings.palette) ||
      old.underlineVisibility != underlineVisibility ||
      old.currentLitId != currentLitId ||
      old.outgoingLitId != outgoingLitId ||
      old.currentLitAlpha != currentLitAlpha ||
      old.outgoingLitAlpha != outgoingLitAlpha ||
      old.currentSelectedOffset != currentSelectedOffset ||
      old.outgoingSelectedOffset != outgoingSelectedOffset ||
      old.currentWordAlpha != currentWordAlpha ||
      old.outgoingWordAlpha != outgoingWordAlpha ||
      old.earIndex != earIndex ||
      old.textDirection != textDirection ||
      old.textScaler != textScaler;
}
