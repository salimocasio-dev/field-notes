import 'dart:async';

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/room/room_hud_focus.dart';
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
                              text: text,
                              reduceMotion: reduceMotion,
                              builder: _words,
                            )
                          : _words(const <int>{})),
              ],
            ),
          ),
          const SizedBox(width: 4),
          RoomHudFocus(
            onActivate: onReplay,
            child: TownRoomRoundButton(
              key: TownRoomKeys.captionReplayKey,
              icon: NocheIcons.replay,
              semanticLabel: TownWording.replayLineSemantic,
              onPressed: onReplay,
            ),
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

  Widget _words([Set<int> syllableHighlightIndices = const <int>{}]) {
    final words = text
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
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
            for (var i = 0; i < words.length; i++)
              Builder(
                builder: (wordContext) {
                  final item = lookup.lookup(
                    words[i],
                    fullSubtitle: text,
                    wordIndex: i,
                  );
                  final target =
                      syllableHighlightIndices.contains(i) ||
                      (item != null && targetWordIds.contains(item.id));
                  return TownCaptionWord(
                    text: words[i],
                    selected: selectedWordIndex == i,
                    textDirection: dir,
                    script: script,
                    locale: locale,
                    style: base.copyWith(
                      color: target ? NocheColors.next : NocheColors.text,
                    ),
                    onTap: () => onTapWord(
                      words[i],
                      fullSubtitle: text,
                      wordIndex: i,
                      anchor: _boxOf(wordContext),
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
    child: RoomHudFocus(
      onActivate: onTap,
      child: TownRoomRoundButton(
        key: TownRoomKeys.captionChipKey,
        icon: NocheIcons.replay,
        semanticLabel: TownWording.replayLineSemantic,
        onPressed: onTap,
      ),
    ),
  );
}

class _SyllableWordList extends StatefulWidget {
  const _SyllableWordList({
    required this.text,
    required this.reduceMotion,
    required this.builder,
  });

  final String text;
  final bool reduceMotion;
  final Widget Function(Set<int> highlightedIndices) builder;

  @override
  State<_SyllableWordList> createState() => _SyllableWordListState();
}

class _SyllableWordListState extends State<_SyllableWordList> {
  late List<int> _syllableIndices;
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
    if (oldWidget.text != widget.text ||
        oldWidget.reduceMotion != widget.reduceMotion) {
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
    final words = widget.text
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final indices = <int>{};
    for (var i = 0; i < words.length; i++) {
      if (words[i] == '—') {
        if (i > 0) indices.add(i - 1);
        if (i + 1 < words.length) indices.add(i + 1);
      } else if (words[i].contains('—')) {
        indices.add(i);
      }
    }
    _syllableIndices = indices.toList()..sort();
    if (_syllableIndices.isEmpty || widget.reduceMotion) {
      _step = _syllableIndices.length;
      return;
    }
    _step = 0;
    _timer = Timer.periodic(TownMotion.syllableHighlightStep, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_step + 1 >= _syllableIndices.length) {
        timer.cancel();
        setState(() => _step = _syllableIndices.length);
        return;
      }
      setState(() => _step++);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_syllableIndices.isEmpty) {
      return widget.builder(const <int>{});
    }
    final active = _step >= _syllableIndices.length
        ? _syllableIndices.toSet()
        : <int>{_syllableIndices[_step]};
    return widget.builder(active);
  }
}
