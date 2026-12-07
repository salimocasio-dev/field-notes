import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/entry_screen.dart';
import 'package:feature_library/src/reader_model.dart';
import 'package:feature_library/src/reader_pagination.dart';
import 'package:feature_library/src/text_reader.dart';
import 'package:feature_library/src/wording.dart';
import 'package:material_ui/material_ui.dart';

class ReaderMissingView extends StatelessWidget {
  const ReaderMissingView({
    super.key,
    required this.backButton,
    required this.palette,
    required this.textDirection,
    required this.message,
  });

  final Widget backButton;
  final ReaderPalette palette;
  final TextDirection textDirection;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: textDirection,
      child: Material(
        color: palette.ground,
        child: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 56,
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
                  child: Row(children: [backButton]),
                ),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 28,
                    ),
                    child: Text(
                      message,
                      textAlign: TextAlign.center,
                      style: NocheType.body.copyWith(color: palette.label),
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
}

class ReaderFinPage extends StatelessWidget {
  const ReaderFinPage({
    super.key,
    required this.doc,
    required this.lang,
    required this.palette,
    required this.onGoToLibrary,
    required this.onReadAgain,
  });

  final ReaderDocument doc;
  final Language lang;
  final ReaderPalette palette;
  final VoidCallback onGoToLibrary;
  final VoidCallback onReadAgain;

  @override
  Widget build(BuildContext context) {
    final locale = Locale(lang.code);
    final textDirection = lang.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              LibraryWording.readerFin,
              key: const Key('reader-fin-title'),
              textAlign: TextAlign.center,
              style: NocheType.pageTitle.copyWith(color: palette.heading),
            ),
            const SizedBox(height: 8),
            Text(
              doc.title,
              textAlign: TextAlign.center,
              textDirection: textDirection,
              locale: locale,
              style: NocheType.forScript(
                NocheType.body,
                lang.script,
              ).copyWith(color: palette.label),
            ),
            const SizedBox(height: 32),
            NochePrimaryButton(
              key: const Key('reader-fin-library'),
              label: LibraryWording.backToLibrary,
              small: true,
              onPressed: onGoToLibrary,
            ),
            const SizedBox(height: 12),
            Pressable(
              key: const Key('reader-fin-again'),
              onPressed: onReadAgain,
              semanticLabel: LibraryWording.readAgain,
              builder: (context, _) => Container(
                constraints: const BoxConstraints(minHeight: NocheSize.touch),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(NocheSize.pillRadius),
                  border: Border.all(color: palette.rule, width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    NocheIcon(
                      NocheIcons.replay,
                      size: 18,
                      color: palette.heading,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      LibraryWording.readAgain,
                      style: NocheType.button.copyWith(color: palette.heading),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ReaderFooter extends StatelessWidget {
  const ReaderFooter({
    super.key,
    required this.doc,
    required this.lang,
    required this.palette,
    required this.pages,
    required this.pageIndex,
    required this.showingFin,
    required this.playing,
    required this.speedLabel,
    required this.onTurnBackward,
    required this.onTurnForward,
    required this.onRepeatSentence,
    required this.onToggleListen,
    required this.onCycleSpeed,
  });

  final ReaderDocument doc;
  final Language lang;
  final ReaderPalette palette;
  final List<ReaderPage> pages;
  final int pageIndex;
  final bool showingFin;
  final bool playing;
  final String speedLabel;
  final VoidCallback onTurnBackward;
  final VoidCallback onTurnForward;
  final VoidCallback onRepeatSentence;
  final VoidCallback onToggleListen;
  final VoidCallback onCycleSpeed;

  @override
  Widget build(BuildContext context) {
    final motion = NocheMotion.of(context);
    final total = math.max(1, pages.length);
    final current = pages.isEmpty ? 1 : pageIndex + 1;
    final minLeft = pages.isEmpty ? 1 : pages[pageIndex].minutesLeftInChapter;
    final canGoBack = showingFin || pageIndex > 0;
    final canGoForward = !showingFin && pages.isNotEmpty;
    final isLastPage = pages.isNotEmpty && pageIndex >= pages.length - 1;

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Pressable(
                key: const Key('reader-prev-page'),
                disc: true,
                onPressed: canGoBack ? onTurnBackward : null,
                semanticLabel: ReaderTexts.previousPage,
                builder: (context, _) => Container(
                  width: NocheSize.touch,
                  height: NocheSize.touch,
                  alignment: AlignmentDirectional.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.rule, width: 1),
                  ),
                  child: NocheIcon(
                    NocheIcons.back,
                    size: 22,
                    strokeWidth: 2.2,
                    color: canGoBack ? palette.chromeIcon : palette.rule,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: showingFin
                          ? MainAxisAlignment.start
                          : MainAxisAlignment.spaceBetween,
                      children: [
                        Semantics(
                          readOnly: true,
                          label: NocheA11y.label(
                            NocheA11y.pageProgress,
                            courseWords: lang.a11yWords,
                            args: {'current': '$current', 'total': '$total'},
                          ),
                          child: ExcludeSemantics(
                            child: NocheLtr(
                              child: Text(
                                '$current / $total',
                                key: const Key('reader-page-counter'),
                                style: NocheType.bodySmall.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: palette.label,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (!showingFin)
                          Semantics(
                            readOnly: true,
                            label: NocheA11y.label(
                              NocheA11y.minutesRemaining,
                              courseWords: lang.a11yWords,
                              args: {'minutes': '$minLeft'},
                            ),
                            child: ExcludeSemantics(
                              child: NocheLtr(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    NocheIcon(
                                      NocheIcons.clock,
                                      size: 14,
                                      strokeWidth: 2.4,
                                      color: palette.label,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '$minLeft min',
                                      style: NocheType.bodySmall.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: palette.label,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TweenAnimationBuilder<double>(
                      key: ValueKey(
                        'reader-progress-bar-anim:${pages.isNotEmpty}',
                      ),
                      tween: Tween<double>(
                        end: showingFin ? 1.0 : current / total,
                      ),
                      duration: motion.reduced ? Duration.zero : motion.move,
                      curve: motion.travel,
                      builder: (context, animatedValue, _) => NocheProgressBar(
                        value: animatedValue,
                        height: 4,
                        trackColor: palette.track,
                        color: palette.label,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Pressable(
                key: const Key('reader-next-page'),
                disc: true,
                onPressed: canGoForward ? onTurnForward : null,
                semanticLabel: isLastPage
                    ? ReaderTexts.finishBook
                    : ReaderTexts.nextPage,
                builder: (context, _) => Container(
                  width: NocheSize.touch,
                  height: NocheSize.touch,
                  alignment: AlignmentDirectional.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: palette.rule, width: 1),
                  ),
                  child: Transform.flip(
                    flipX: true,
                    child: NocheIcon(
                      NocheIcons.back,
                      size: 22,
                      strokeWidth: 2.2,
                      color: canGoForward ? palette.chromeIcon : palette.rule,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (doc.hasAudio && !showingFin) ...[
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Pressable(
                  disc: true,
                  onPressed: onRepeatSentence,
                  semanticLabel: NocheA11y.label(
                    NocheA11y.sentenceAgain,
                    courseWords: lang.a11yWords,
                  ),
                  builder: (context, _) => Container(
                    width: NocheSize.touch,
                    height: NocheSize.touch,
                    alignment: AlignmentDirectional.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: palette.rule, width: 1),
                    ),
                    child: NocheIcon(
                      NocheIcons.sentenceAgain,
                      size: 22,
                      strokeWidth: 2.2,
                      color: palette.chromeIcon,
                    ),
                  ),
                ),
                const SizedBox(width: 32),
                ReaderPlayDisc(
                  playing: playing,
                  semanticLabel: NocheA11y.label(
                    playing ? NocheA11y.pause : NocheA11y.listen,
                    courseWords: lang.a11yWords,
                  ),
                  onPressed: onToggleListen,
                ),
                const SizedBox(width: 32),
                Pressable(
                  disc: true,
                  onPressed: onCycleSpeed,
                  semanticLabel:
                      '${NocheA11y.label(NocheA11y.speed, courseWords: lang.a11yWords)}: $speedLabel',
                  builder: (context, _) => Container(
                    width: NocheSize.touch,
                    height: NocheSize.touch,
                    alignment: AlignmentDirectional.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: palette.rule, width: 1),
                    ),
                    child: NocheLtr(
                      child: Text(
                        speedLabel,
                        style: NocheType.bodySmall.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1,
                          color: palette.chromeIcon,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class ReaderPlayDisc extends StatelessWidget {
  const ReaderPlayDisc({
    super.key,
    required this.playing,
    required this.semanticLabel,
    required this.onPressed,
  });

  final bool playing;
  final String semanticLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final motion = NocheMotion.of(context);
    return Pressable(
      key: const Key('reader-play-disc'),
      onPressed: onPressed,
      semanticLabel: semanticLabel,
      disc: true,
      builder: (context, _) => Container(
        width: NocheSize.disc,
        height: NocheSize.disc,
        alignment: AlignmentDirectional.center,
        decoration: const BoxDecoration(
          color: NocheColors.next,
          shape: BoxShape.circle,
        ),
        child: Stack(
          alignment: AlignmentDirectional.center,
          children: [
            AnimatedOpacity(
              key: const Key('reader-play-icon'),
              opacity: playing ? 0.0 : 1.0,
              duration: motion.quick,
              curve: motion.enter,
              child: const NocheIcon(
                NocheIcons.play,
                size: 28,
                color: NocheColors.onAccent,
              ),
            ),
            AnimatedOpacity(
              key: const Key('reader-pause-icon'),
              opacity: playing ? 1.0 : 0.0,
              duration: motion.quick,
              curve: motion.enter,
              child: const NocheIcon(
                NocheIcons.pause,
                size: 26,
                color: NocheColors.onAccent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ReaderLearnWordMeaningSheet extends StatefulWidget {
  const ReaderLearnWordMeaningSheet({super.key, required this.onSubmit});

  final ValueChanged<String> onSubmit;

  @override
  State<ReaderLearnWordMeaningSheet> createState() =>
      _ReaderLearnWordMeaningSheetState();
}

class _ReaderLearnWordMeaningSheetState
    extends State<ReaderLearnWordMeaningSheet> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _error = LibraryWording.needMeaning);
      return;
    }
    widget.onSubmit(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('reader-learn-meaning-field'),
            controller: _controller,
            autofocus: true,
            cursorColor: NocheColors.next,
            style: entryFieldStyle(NocheType.body, NocheColors.text),
            textInputAction: TextInputAction.done,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
            decoration: entryDecoration(
              labelText: LibraryWording.meaningLabel,
              hintText: LibraryWording.meaningHint,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('reader-learn-meaning-error'),
                style: NocheType.bodySmall.copyWith(color: NocheColors.text),
              ),
            ),
          ],
          const SizedBox(height: 16),
          NochePrimaryButton(
            key: const Key('reader-learn-meaning-submit'),
            label: LibraryWording.learnThisWord,
            small: true,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}

Future<void> showReaderChaptersSheet(
  BuildContext context, {
  required ReaderDocument doc,
  required List<ReaderPage> Function() currentPages,
  required int pageIndex,
  required Language language,
  required ValueChanged<int> onSelectPage,
}) async {
  final initialPages = currentPages();
  if (initialPages.isEmpty) return;
  final courseDir = language.direction == LanguageDirection.rtl
      ? TextDirection.rtl
      : TextDirection.ltr;
  final currentChapter =
      initialPages[pageIndex.clamp(0, initialPages.length - 1)].chapterIndex;
  final locale = Locale(language.code);

  await showNocheSheet<void>(
    context,
    title: NocheA11y.label(NocheA11y.chapters, courseWords: language.a11yWords),
    closeLabel: NocheA11y.label(
      NocheA11y.closeSheet,
      courseWords: language.a11yWords,
    ),
    builder: (context, close) => Directionality(
      textDirection: courseDir,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < doc.chapters.length; i++)
            _ChapterRow(
              chapter: doc.chapters[i],
              selected: i == currentChapter,
              language: language,
              locale: locale,
              showTopBorder: i > 0,
              onPressed: () {
                close();
                final targetPage = currentPages().indexWhere(
                  (p) => p.chapterIndex == i,
                );
                if (targetPage >= 0) {
                  onSelectPage(targetPage);
                }
              },
            ),
        ],
      ),
    ),
  );
}

class _ChapterRow extends StatelessWidget {
  const _ChapterRow({
    required this.chapter,
    required this.selected,
    required this.language,
    required this.locale,
    required this.showTopBorder,
    required this.onPressed,
  });

  final ReaderChapterDoc chapter;
  final bool selected;
  final Language language;
  final Locale locale;
  final bool showTopBorder;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final courseDir = language.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final hasLabel = chapter.label != null && chapter.label!.trim().isNotEmpty;
    final labelText = hasLabel
        ? '${chapter.label} · ${chapter.title}'
        : chapter.title;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: labelText,
      selected: selected,
      builder: (context, _) => Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
        decoration: showTopBorder
            ? const BoxDecoration(
                border: Border(
                  top: BorderSide(color: NocheColors.line, width: 1),
                ),
              )
            : null,
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hasLabel) ...[
                    Text(
                      chapter.label!.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: courseDir,
                      locale: locale,
                      style: NocheType.forScript(
                        NocheType.label,
                        language.script,
                      ).copyWith(color: NocheColors.label),
                    ),
                    const SizedBox(height: 2),
                  ],
                  Text(
                    chapter.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textDirection: courseDir,
                    locale: locale,
                    style: NocheType.forScript(
                      NocheType.row,
                      language.script,
                    ).copyWith(color: NocheColors.text),
                  ),
                ],
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 12),
              Container(
                width: 32,
                height: 32,
                alignment: AlignmentDirectional.center,
                decoration: const BoxDecoration(
                  color: NocheColors.text,
                  shape: BoxShape.circle,
                ),
                child: const NocheIcon(
                  NocheIcons.check,
                  size: 18,
                  color: NocheColors.ground,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
