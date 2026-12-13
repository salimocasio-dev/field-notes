/// The word sheet (app.html: `palabra`, `oyeLinea`; boards
/// `Noche-Palabra-Hoja`): the picture, the word, what it means, Ear and Mouth
/// with when each comes back, "Heard in", and for a word he added where it
/// came from, its games and Remove. Styled with Noche tokens and
/// [showNocheSheet].
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_words/src/clip_loop.dart';
import 'package:feature_words/src/text_rules.dart';
import 'package:feature_words/src/word_lookup.dart';
import 'package:feature_words/src/word_parts.dart';
import 'package:feature_words/src/wording.dart';
import 'package:feature_words/src/words_view.dart';
import 'package:material_ui/material_ui.dart';

/// The word sheet, for [showNocheSheet]: call `showNocheSheet(context,
/// builder: sheet.build)`, then [closed] when the sheet route completes so any
/// playing clip stops at once and a changed meaning is saved.
class WordSheet {
  WordSheet({
    required this.services,
    required this.record,
    this.picturePath,
    this.imageUrl = defaultWordImageUrl,
    this.imageProvider = networkWordImage,
    required this.lines,
    this.stageMax = defaultStageMax,
  }) : loop = ClipLoop(
         clips: services.clips,
         haptics: services.haptics,
         phoneVoice: services.phoneVoice,
       );

  final Services services;
  final WordRecord record;
  final String? picturePath;
  final WordImageUrl imageUrl;
  final WordImageProvider imageProvider;
  final List<HeardLine> lines;
  final int stageMax;

  /// One sound at a time: the speaker and the "Heard in" buttons.
  final ClipLoop loop;

  /// The meaning field of a word he added that the course does not know. The
  /// body of the sheet owns and disposes both.
  final TextEditingController meaningController = TextEditingController();
  final FocusNode meaningFocus = FocusNode();

  VoidCallback? _close;
  bool _removed = false;
  bool _built = false;
  bool _bodyGone = false;

  // What the sheet shows, as it stood when it opened.
  late final ServingView serving = ServingView(
    services.course,
    services.progress,
  );
  late final AddedWord? added = services.progress.addedWord(record.w);
  late final RepasoWord? courseWord = serving.serving?.courseWord(record.w);
  late final String? soloClip = soloClipOf(services.course, courseWord?.solo);

  /// The meaning the course brings, else the added word's, else null.
  late final String? meaning = () {
    final m = courseWord?.meaning?.trim();
    if (m != null && m.isNotEmpty) return m;
    return added?.meaning;
  }();

  /// Whether the learner may change the meaning: a word he added that the
  /// course does not know.
  late final bool editable = added != null && !serving.courseKnows(record.w);

  late final List<RepasoGame> games = added == null
      ? const []
      : (serving.serving?.gamesFor(record.w) ?? const []);

  /// The builder of [showNocheSheet].
  Widget build(BuildContext context, VoidCallback close) {
    _built = true;
    _close = close;
    return _WordSheetBody(sheet: this);
  }

  /// Saves what he typed in the meaning field: trimmed; blank saves nothing
  /// and the field goes back to the stored meaning; unchanged saves nothing.
  void commitMeaning() {
    if (_removed || _bodyGone || !editable) return;
    final stored = services.progress.addedWord(record.w)?.meaning ?? '';
    final text = meaningController.text.trim();
    if (text.isEmpty) {
      meaningController.text = stored;
      return;
    }
    if (text == stored) return;
    services.progress.editAddedWord(record.w, meaning: text);
  }

  /// Takes the word out of Repaso and closes the sheet. A second call does
  /// nothing, and a meaning typed before it is not saved.
  void remove() {
    if (_removed) return;
    _removed = true;
    services.haptics.tick();
    services.progress.removeAddedWord(record.w);
    _close?.call();
  }

  /// app.html: cierra (`paraLeer()`): what is playing stops, and no run of it
  /// goes on; the meaning he changed is saved. Called at once when the sheet
  /// is closed, and again on dispose.
  void closed() {
    if (!_built) return;
    commitMeaning();
    loop.closed();
  }

  /// Disposes controllers and [loop] if the sheet was never built into a body.
  void disposeIfUnbuilt() {
    if (_built || _bodyGone) return;
    _bodyGone = true;
    loop.dispose();
    meaningController.dispose();
    meaningFocus.dispose();
  }
}

class _WordSheetBody extends StatefulWidget {
  const _WordSheetBody({required this.sheet});

  final WordSheet sheet;

  @override
  State<_WordSheetBody> createState() => _WordSheetBodyState();
}

class _WordSheetBodyState extends State<_WordSheetBody> {
  bool _confirming = false;

  WordSheet get _sheet => widget.sheet;
  Services get _s => _sheet.services;

  @override
  void initState() {
    super.initState();
    if (_sheet.editable) {
      _sheet.meaningController.text = _sheet.meaning ?? '';
      _sheet.meaningFocus.addListener(_focusChanged);
    }
  }

  void _focusChanged() {
    if (!_sheet.meaningFocus.hasFocus) _sheet.commitMeaning();
  }

  @override
  void dispose() {
    // Save any pending edit before the controllers are disposed (covers
    // external navigation/unmount, e.g. browser or system back).
    _sheet.meaningFocus.removeListener(_focusChanged);
    _sheet.commitMeaning();
    _sheet._bodyGone = true;
    _sheet.loop.dispose();
    _sheet.meaningController.dispose();
    _sheet.meaningFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = _sheet.record;
    final rawPath = _sheet.picturePath?.trim();
    final picturePath =
        rawPath != null && WordPictureEntry.isValidAssetPath(rawPath)
        ? rawPath
        : null;
    final lang = _s.course.language;
    final courseDir = courseDirection(lang);
    final courseLocale = Locale(lang.code);
    final tokens = wordTokens(r.w, language: lang);
    final now = _s.clock.nowMs();
    final isAdded = _sheet.added != null;
    final back = earReturnLine(
      record: r,
      serves: _sheet.serving.canServe(r.w),
      returnsInStory: _sheet.serving.returnsInStory(r.w),
      nowMs: now,
    );
    final mouthBack = (r.mouth.etapa == 0 && r.mouth.n == 0)
        ? WordsWording.notSaidYet
        : comesBack(effectiveDueMs(r.mouth, now), now);
    final wordStyle = NocheType.forScript(
      NocheType.placeTitle,
      lang.script,
    ).copyWith(color: NocheColors.text);
    final solo = _sheet.soloClip;
    final usesPhoneVoice =
        solo == null && _sheet.loop.canSpeak(lang.recognitionLocale);
    final speaker = solo != null
        ? SpeakerButton(clipId: solo, loop: _sheet.loop)
        : usesPhoneVoice
        ? PhoneVoiceSpeaker(
            word: r.w,
            locale: lang.recognitionLocale,
            loop: _sheet.loop,
          )
        : null;

    final heading = Text(
      r.w,
      key: const Key('word-sheet-heading'),
      textAlign: TextAlign.center,
      textDirection: courseDir,
      locale: courseLocale,
      style: wordStyle,
    );

    return Directionality(
      textDirection: courseDir,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isAdded) _originRow(_sheet.added!),
          if (picturePath != null) ...[
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 16),
              child: Center(
                // Shrink-wrapped to the picture: the speaker sits inside its
                // top end corner.
                child: Stack(
                  children: [
                    WordPicture(
                      path: picturePath,
                      imageUrl: _sheet.imageUrl,
                      imageProvider: _sheet.imageProvider,
                    ),
                    if (speaker != null)
                      PositionedDirectional(top: 8, end: 8, child: speaker),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 16),
              child: heading,
            ),
          ] else
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 16),
              child: _tile(
                heading: heading,
                caption: _sheet.serving.courseKnows(r.w)
                    ? WordsWording.noPictureYet
                    : WordsWording.noPicture,
                speaker: speaker,
                wideSpeaker: usesPhoneVoice,
              ),
            ),
          if (_sheet.editable)
            _meaningField()
          else if (_sheet.meaning != null)
            _meansRow(_sheet.meaning!),
          _stageRow(
            WordsWording.ear,
            r.ear.etapa,
            back,
            key: const Key('word-sheet-comes-back'),
          ),
          _stageRow(WordsWording.mouth, r.mouth.etapa, mouthBack),
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 8),
            child: Text(
              WordsWording.stageDotsLegend(_sheet.stageMax),
              key: const Key('word-sheet-dots-legend'),
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ),
          if (isAdded && _sheet.added!.sentence != null) ...[
            const SizedBox(height: 24),
            const NocheSectionLabel(WordsWording.itsSentence, bottomGap: 12),
            NocheCard(
              padding: const EdgeInsetsDirectional.all(16),
              child: Text.rich(
                _lineSpan(_sheet.added!.sentence!, tokens, lang),
                textDirection: courseDir,
                locale: courseLocale,
              ),
            ),
          ],
          if (_sheet.lines.isNotEmpty) ...[
            const SizedBox(height: 24),
            const NocheSectionLabel(WordsWording.heardIn, bottomGap: 12),
            ListenableBuilder(
              listenable: _sheet.loop,
              builder: (context, _) => NocheCard(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < _sheet.lines.length; i++)
                      _HeardLineRow(
                        line: _sheet.lines[i],
                        span: _lineSpan(_sheet.lines[i].text, tokens, lang),
                        storyStyle: NocheType.forScript(
                          NocheType.bodySmall,
                          lang.script,
                        ).copyWith(color: NocheColors.label),
                        courseDir: courseDir,
                        courseLocale: courseLocale,
                        playing: _sheet.loop.playing == _sheet.lines[i].clipId,
                        showDivider: i < _sheet.lines.length - 1,
                        onPlay: () =>
                            _sheet.loop.toggle(_sheet.lines[i].clipId),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (isAdded) ...[
            if (_sheet.games.isNotEmpty) _appearsIn(),
            const SizedBox(height: 8),
            _removeArea(r.w, lang, courseLocale),
          ],
        ],
      ),
    );
  }

  /// "You added this" and where it came from.
  Widget _originRow(AddedWord a) {
    final String from;
    switch (a.source) {
      case AddedWordSource.video:
        from = WordsWording.keptFromVideo(a.sourceTitle);
      case AddedWordSource.text:
        from = WordsWording.keptFromText(a.sourceTitle);
      case AddedWordSource.typed || AddedWordSource.migrated:
        final days = _daysAgo(a.addedAt, _s.clock.nowMs());
        from = days <= 0
            ? WordsWording.typedToday
            : days == 1
            ? WordsWording.typedYesterday
            : WordsWording.typedDaysAgo(days);
    }
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const WordTag(
            WordsWording.youAddedThis,
            color: NocheColors.listening,
            icon: NocheIcons.plus,
          ),
          Text(
            from,
            style: NocheType.bodySmall.copyWith(color: NocheColors.label),
          ),
        ],
      ),
    );
  }

  /// Whole local calendar days from [addedAt] to [now].
  static int _daysAgo(int addedAt, int now) {
    final a = DateTime.fromMillisecondsSinceEpoch(addedAt);
    final b = DateTime.fromMillisecondsSinceEpoch(now);
    return DateTime.utc(
      b.year,
      b.month,
      b.day,
    ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
  }

  Widget _tile({
    required Widget heading,
    required String caption,
    required Widget? speaker,
    bool wideSpeaker = false,
  }) {
    return Container(
      key: const Key('word-sheet-tile'),
      constraints: const BoxConstraints(minHeight: 104),
      decoration: BoxDecoration(
        color: NocheColors.ground,
        borderRadius: BorderRadius.circular(NocheSize.tileRadius),
      ),
      child: Stack(
        alignment: AlignmentDirectional.center,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: speaker == null
                  ? 16
                  : wideSpeaker
                  ? 96
                  : 64,
              vertical: 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                heading,
                const SizedBox(height: 4),
                Text(
                  caption,
                  textAlign: TextAlign.center,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
              ],
            ),
          ),
          if (speaker != null)
            PositionedDirectional(top: 12, end: 12, child: speaker),
        ],
      ),
    );
  }

  Widget _meansRow(String meaning) {
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: NocheColors.line)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              WordsWording.means,
              style: NocheType.bodyLarge.copyWith(
                color: NocheColors.text,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                meaning,
                style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _meaningField() {
    return Container(
      padding: const EdgeInsetsDirectional.only(top: 4, bottom: 16),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: NocheColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FieldLabel(WordsWording.yourMeaning),
          NocheField(
            key: const Key('word-sheet-meaning-field'),
            semanticLabel: WordsWording.yourMeaning,
            controller: _sheet.meaningController,
            focusNode: _sheet.meaningFocus,
            hint: WordsWording.meaningHint,
            textDirection: TextDirection.ltr,
            onSubmitted: (_) => _sheet.commitMeaning(),
          ),
          const SizedBox(height: 8),
          const NoteText(WordsWording.sheetMeaningNote),
        ],
      ),
    );
  }

  Widget _stageRow(String skill, int stage, String back, {Key? key}) {
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: NocheColors.line)),
      ),
      child: Row(
        children: [
          // The dots of Ear and Mouth start at the same place, unless the
          // label is larger than that.
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64),
            child: Text(
              skill,
              style: NocheType.bodyLarge.copyWith(
                color: NocheColors.text,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 16),
          StageDots(skill: skill, stage: stage, max: _sheet.stageMax),
          if (back.isNotEmpty) ...[
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                back,
                key: key,
                textAlign: TextAlign.end,
                style: NocheType.body.copyWith(color: NocheColors.label),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _appearsIn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        const NocheSectionLabel(WordsWording.appearsIn, bottomGap: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final g in _sheet.games) GameChip(WordsWording.gameName(g)),
          ],
        ),
        const SizedBox(height: 12),
        const NoteText(WordsWording.gamesNote),
      ],
    );
  }

  Widget _removeArea(String word, Language lang, Locale locale) {
    if (!_confirming) {
      return Center(
        child: TextAction(
          key: const Key('word-sheet-remove'),
          label: WordsWording.removeFromReview,
          onPressed: () {
            _s.haptics.tick();
            setState(() => _confirming = true);
          },
        ),
      );
    }
    final own = _sheet.editable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text(
          WordsWording.removeQuestion(word),
          locale: locale,
          style: NocheType.bodyLarge.copyWith(
            color: NocheColors.text,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        NoteText(
          own ? WordsWording.removeBodyOwn : WordsWording.removeBodyCourse,
        ),
        const SizedBox(height: 12),
        NocheOutlineButton(
          key: const Key('word-sheet-keep'),
          label: WordsWording.keepIt,
          onPressed: () {
            _s.haptics.tick();
            setState(() => _confirming = false);
          },
        ),
        const SizedBox(height: 8),
        NochePrimaryButton.text(
          key: const Key('word-sheet-remove-confirm'),
          label: WordsWording.remove,
          small: true,
          onPressed: _sheet.remove,
        ),
      ],
    );
  }

  /// The line, with the word bold inside it and the text unchanged.
  TextSpan _lineSpan(String text, List<String> tokens, Language language) {
    final baseStyle = NocheType.forScript(
      NocheType.body,
      language.script,
    ).copyWith(color: NocheColors.text);
    final boldStyle = baseStyle.copyWith(fontWeight: FontWeight.w700);
    final spans = <TextSpan>[];
    var pos = 0;
    for (final o in occurrences(text, [tokens], language: language)) {
      if (o.a > pos) spans.add(TextSpan(text: text.substring(pos, o.a)));
      spans.add(TextSpan(text: text.substring(o.a, o.z), style: boldStyle));
      pos = o.z;
    }
    if (pos < text.length) spans.add(TextSpan(text: text.substring(pos)));
    return TextSpan(style: baseStyle, children: spans);
  }
}

class _HeardLineRow extends StatelessWidget {
  const _HeardLineRow({
    required this.line,
    required this.span,
    required this.storyStyle,
    required this.courseDir,
    required this.courseLocale,
    required this.playing,
    required this.showDivider,
    required this.onPlay,
  });

  final HeardLine line;
  final TextSpan span;
  final TextStyle storyStyle;
  final TextDirection courseDir;
  final Locale courseLocale;
  final bool playing;
  final bool showDivider;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsetsDirectional.symmetric(vertical: 12),
      decoration: showDivider
          ? const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: NocheColors.line, width: 1),
              ),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(span, textDirection: courseDir, locale: courseLocale),
                const SizedBox(height: 4),
                Text(
                  line.storyTitle,
                  textDirection: courseDir,
                  locale: courseLocale,
                  style: storyStyle,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Pressable(
            key: ValueKey('heard-line-play:${line.clipId}'),
            onPressed: onPlay,
            semanticLabel: WordsWording.playLineSemantic(line.text),
            builder: (context, pressed) => Transform.scale(
              scale: pressed ? 0.94 : 1,
              child: Container(
                width: NocheSize.touch,
                height: NocheSize.touch,
                alignment: AlignmentDirectional.center,
                decoration: const BoxDecoration(
                  color: NocheColors.chip,
                  shape: BoxShape.circle,
                ),
                child: NocheIcon(
                  playing ? NocheIcons.pause : NocheIcons.play,
                  size: 20,
                  color: NocheColors.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
