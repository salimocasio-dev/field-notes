import 'dart:async';

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// A caption word was tapped; [anchor] is its box on the screen.
typedef RoomCaptionWordTap = void Function(
  String word, {
  required String fullSubtitle,
  required int wordIndex,
  required Rect? anchor,
});

/// The caption card: who speaks, the line in words that can be tapped, and a
/// button that says the line again.
///
/// The line is at most three lines tall; what does not fit is cut. Words the
/// line is about are drawn in the Next colour.
class RoomCaptionCard extends StatelessWidget {
  const RoomCaptionCard({
    super.key,
    required this.text,
    required this.script,
    required this.dir,
    required this.locale,
    required this.lookup,
    required this.targetWordIds,
    required this.onTapWord,
    required this.onReplay,
    this.speakerName,
    this.selectedWordIndex,
    this.onWalkAway,
    this.maxWidth,
    this.locked = false,
    this.highlightSyllables = false,
    this.playGeneration = 0,
    this.clipDuration,
    this.reduceMotion = false,
  });

  /// The most lines of words the card shows.
  static const int maxLines = 3;

  final String text;
  final String script;
  final TextDirection dir;
  final Locale locale;

  /// Finds which word of the pack a caption word is.
  final TownWordLookup lookup;

  /// The pack words the line is about.
  final Set<String> targetWordIds;
  final RoomCaptionWordTap onTapWord;
  final VoidCallback onReplay;

  /// Shown above the line, when somebody speaks it.
  final String? speakerName;

  /// The word whose meaning is open.
  final int? selectedWordIndex;

  /// Shown at the end of the name row while a prompt is open.
  final VoidCallback? onWalkAway;

  /// The widest the card gets, centred; null for the full width.
  final double? maxWidth;

  /// A hint about something locked: a lock and plain text, no tappable words.
  final bool locked;

  /// Progressively highlights em-dash syllable chunks on modeling beats.
  final bool highlightSyllables;
  final int playGeneration;
  final Duration? clipDuration;

  /// Disables progressive timers when reduced motion is preferred.
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final name = speakerName;
    final showName = name != null && name.isNotEmpty;
    final card = Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: NocheColors.panel.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(NocheSize.chipRadius),
        border: Border.all(color: NocheColors.line, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showName || onWalkAway != null) _nameRow(name),
                locked
                    ? _lockedText()
                    : (highlightSyllables && text.contains('—')
                          ? _SyllableWordList(
                              key: ValueKey(playGeneration),
                              clipDuration: clipDuration,
                              tokens: lookup.tokenize(text),
                              reduceMotion: reduceMotion,
                              builder: _words,
                            )
                          : _words(lookup.tokenize(text), const <int, int>{})),
              ],
            ),
          ),
          const SizedBox(width: 4),
          TownRoomRoundButton(
            key: TownRoomKeys.captionReplayKey,
            icon: NocheIcons.replay,
            semanticLabel: TownWording.replayLineSemantic,
            onPressed: onReplay,
          ),
        ],
      ),
    );
    final max = maxWidth;
    return max == null
        ? card
        : Align(
            alignment: AlignmentDirectional.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: max),
              child: card,
            ),
          );
  }

  Widget _nameRow(String? name) => Row(
    children: [
      if (name != null && name.isNotEmpty)
        Flexible(
          child: Semantics(
            button: true,
            label: name,
            excludeSemantics: true,
            onTap: onReplay,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onReplay,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 28),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 1,
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: dir,
                    locale: locale,
                    style: NocheType.labelStrong.copyWith(
                      color: NocheColors.next,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      const Spacer(),
      if (onWalkAway != null)
        Semantics(
          button: true,
          label: TownWording.walkAwayButton,
          excludeSemantics: true,
          onTap: onWalkAway,
          child: GestureDetector(
            key: TownRoomKeys.walkAwayButtonKey,
            behavior: HitTestBehavior.opaque,
            onTap: onWalkAway,
            child: const SizedBox(
              width: 28,
              height: 28,
              child: Center(
                child: NocheIcon(
                  NocheIcons.close,
                  size: 16,
                  color: NocheColors.label,
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _lockedText() => Row(
    children: [
      Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: NocheIcon(NocheIcons.lock, size: 16, color: NocheColors.label),
      ),
      Expanded(
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: NocheType.bodySmall.copyWith(color: NocheColors.text),
        ),
      ),
    ],
  );

  Widget _words(
    List<TownCaptionToken> tokens,
    Map<int, int> activeSyllableByToken,
  ) {
    final base = NocheType.forScript(NocheType.lessonPrompt, script);
    return ConstrainedBox(
      constraints: const BoxConstraints(
        maxHeight: TownHud.captionWordHeight * maxLines,
      ),
      child: ClipRect(
        child: Wrap(
          textDirection: dir,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < tokens.length; i++)
              Builder(
                builder: (wordContext) {
                  final token = tokens[i];
                  final item = lookup.lookup(
                    token.lookupText,
                    fullSubtitle: text,
                    wordIndex: i,
                  );
                  final activeSyllable = activeSyllableByToken[i];
                  final hasActiveSyllables =
                      activeSyllable != null && token.syllableParts.length > 1;
                  final target =
                      !hasActiveSyllables &&
                      (item != null && targetWordIds.contains(item.id));
                  final litSyllables = !hasActiveSyllables
                      ? const <int>{}
                      : activeSyllable == -2
                      ? <int>{
                          for (var j = 0; j < token.syllableParts.length; j++)
                            j,
                        }
                      : <int>{activeSyllable};
                  return TownCaptionWord(
                    text: token.displayText,
                    syllables: hasActiveSyllables
                        ? token.syllableParts
                        : const <String>[],
                    litSyllables: litSyllables,
                    selected: selectedWordIndex == i,
                    textDirection: dir,
                    script: script,
                    locale: locale,
                    style: base.copyWith(
                      color: target ? NocheColors.next : NocheColors.text,
                    ),
                    onTap: () => onTapWord(
                      token.displayText,
                      fullSubtitle: text,
                      wordIndex: i,
                      anchor: _plateAnchor(wordContext),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  /// [global], a rectangle on the screen, in the coordinates of [context]'s
  /// box; null when there is none.
  static Rect? localRect(BuildContext context, Rect? global) {
    final area = context.findRenderObject();
    if (global == null || area is! RenderBox || !area.attached) return null;
    return area.globalToLocal(global.topLeft) & global.size;
  }

  static Rect? _plateAnchor(BuildContext context) {
    final word = _boxOf(context);
    final card = context.findAncestorRenderObjectOfType<RenderBox>();
    if (word == null || card == null) return word;
    Rect? plate;
    context.visitAncestorElements((e) {
      if (e.widget is RoomCaptionCard) {
        plate = _boxOf(e);
        return false;
      }
      return true;
    });
    return plate == null
        ? word
        : Rect.fromLTRB(word.left, plate!.top, word.right, plate!.bottom);
  }

  static Rect? _boxOf(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

/// The 44 px replay chip the card folds into.
class RoomCaptionChip extends StatelessWidget {
  const RoomCaptionChip({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TownRoomRoundButton(
      key: TownRoomKeys.captionChipKey,
      icon: NocheIcons.replay,
      semanticLabel: TownWording.replayLineSemantic,
      onPressed: onTap,
    ),
  );
}

class _SyllableWordList extends StatefulWidget {
  final Duration? clipDuration;
  const _SyllableWordList({
    super.key,
    this.clipDuration,
    required this.tokens,
    required this.reduceMotion,
    required this.builder,
  });

  final List<TownCaptionToken> tokens;
  final bool reduceMotion;
  final Widget Function(
    List<TownCaptionToken> tokens,
    Map<int, int> activeSyllableByToken,
  )
  builder;

  @override
  State<_SyllableWordList> createState() => _SyllableWordListState();
}

class _SyllableWordListState extends State<_SyllableWordList> {
  late List<({int tokenIdx, int partIdx})> _syllableSteps;
  late Set<int> _syllableTokenIndices;
  int _step = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncSyllables();
  }

  @override
  void didUpdateWidget(covariant _SyllableWordList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        oldWidget.reduceMotion != widget.reduceMotion ||
        (widget.clipDuration != null &&
            oldWidget.clipDuration != widget.clipDuration) ||
        oldWidget.tokens.length != widget.tokens.length ||
        Iterable.generate(widget.tokens.length, (i) => i).any(
          (i) =>
              oldWidget.tokens[i].displayText != widget.tokens[i].displayText,
        );
    if (changed) {
      _timer?.cancel();
      _timer = null;
      _syncSyllables();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _syncSyllables() {
    final steps = <({int tokenIdx, int partIdx})>[];
    final tokenIndices = <int>{};
    for (var ti = 0; ti < widget.tokens.length; ti++) {
      final token = widget.tokens[ti];
      if (!token.hasSyllables) continue;
      tokenIndices.add(ti);
      for (var pi = 0; pi < token.syllableParts.length; pi++) {
        steps.add((tokenIdx: ti, partIdx: pi));
      }
    }
    _syllableSteps = steps;
    _syllableTokenIndices = tokenIndices;
    if (_syllableSteps.isEmpty || widget.reduceMotion) {
      _step = _syllableSteps.length;
      return;
    }
    _step = 0;
    final clip = widget.clipDuration;
    final lead = clip == null ? 0 : _syllableSteps.first.tokenIdx;
    final part = clip == null
        ? TownMotion.syllableHighlightStep
        : clip ~/ (lead + steps.length);
    _step = -lead;
    _timer = Timer.periodic(part, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_step + 1 >= _syllableSteps.length) {
        timer.cancel();
        setState(() => _step = _syllableSteps.length);
        return;
      }
      setState(() => _step++);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_syllableSteps.isEmpty || _step < 0) {
      return widget.builder(widget.tokens, const <int, int>{});
    }
    if (_step >= _syllableSteps.length) {
      return widget.builder(widget.tokens, {
        for (final ti in _syllableTokenIndices) ti: -2,
      });
    }
    final current = _syllableSteps[_step];
    return widget.builder(widget.tokens, {current.tokenIdx: current.partIdx});
  }
}
