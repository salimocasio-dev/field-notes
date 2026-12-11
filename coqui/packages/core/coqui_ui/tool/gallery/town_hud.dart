/// Town HUD gallery page: [TownRoomRoundButton], [TownGoalRingButton],
/// [TownTouchRing], [TownCaptionWord] with [TownWordMeaningBubble], and
/// [TownSurfaceTray] on a 390-wide phone column, left to right or right to left.
///
/// Spanish and Arabic strings below are placeholder preview data only, not
/// course data. The tray's icons are placeholders too.
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'language_samples.dart';

typedef _HudSample = ({
  TextDirection textDirection,
  String script,
  Locale locale,
  String pageTitle,
  List<String> caption,
  int selected,
  String meaning,
  List<String> syllables,
});

// Placeholder words for the preview only; not course data.
final _HudSample _latinSample = (
  textDirection: spanishSample.textDirection,
  script: spanishSample.script,
  locale: spanishSample.locale,
  pageTitle: 'Town HUD · LTR',
  caption: const ['Quiero', 'agua', 'por', 'favor.'],
  selected: 1,
  meaning: 'water',
  syllables: const ['Ma', 'mi?'],
);

// NOT CHECKED BY AN ARABIC SPEAKER. Placeholder words for the preview only; not
// course data.
final _HudSample _arabicSample = (
  textDirection: nocheDevArabicSample.textDirection,
  script: nocheDevArabicSample.script,
  locale: nocheDevArabicSample.locale,
  pageTitle: 'Town HUD · RTL',
  caption: ['لحظة', nocheDevArabicSample.micWords['theySpeak']!, 'مرة', 'أخرى'],
  selected: 1,
  meaning: 'listen',
  syllables: const ['ما', 'ما؟'],
);

const double _width = 390;

// The caption has fixed places, so the bubble's anchor is known without asking
// the layout: four words of 80 x 44 in a pill (1 px border, 8 x 4 padding)
// centred in the stage.
const double _wordWidth = 80;
const double _pillStart = 26;
const double _pillTop = 139;
const double _wordsStart = 35;
const double _wordsTop = 144;

// Centred, so it is the same place in both directions.
const Rect _table = Rect.fromLTWH(135, 230, 120, 40);

/// Phone-sized showcase of every Town HUD piece.
class TownHudGalleryPage extends StatelessWidget {
  const TownHudGalleryPage({
    super.key,
    this.rtl = false,
    this.scrollable = true,
  });

  final bool rtl;
  final bool scrollable;

  _HudSample get _sample => rtl ? _arabicSample : _latinSample;

  Widget _caption(String text) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(24, 20, 24, 8),
    child: Text(
      text,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.start,
      style: NocheType.label.copyWith(color: NocheColors.label),
    ),
  );

  Widget _stage(double height, List<Widget> children) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: SizedBox(
      width: _width,
      height: height,
      child: ColoredBox(
        color: NocheColors.lessonGround,
        child: Stack(children: children),
      ),
    ),
  );

  Widget _goal(int steps, {bool completed = false}) => TownGoalRingButton(
    completedSteps: steps,
    totalSteps: 3,
    completed: completed,
    semanticLabel: 'Goal',
    onPressed: () {},
    child: const NocheIcon(TownIcons.hungry, size: 20, color: NocheColors.text),
  );

  Widget _buttons() => Padding(
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 24),
    child: Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        TownRoomRoundButton(
          icon: NocheIcons.map,
          semanticLabel: 'Map',
          onPressed: () {},
        ),
        TownRoomRoundButton(
          icon: NocheIcons.replay,
          semanticLabel: 'Replay',
          onPressed: () {},
        ),
        _goal(0),
        _goal(2),
        _goal(3, completed: true),
      ],
    ),
  );

  /// A caption word drawn in syllables, at its natural width, the first one lit.
  Widget _syllableWord() {
    final s = _sample;
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 24),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TownCaptionWord(
          text: s.syllables.join(' \u2014 '),
          syllables: s.syllables,
          litSyllables: const {0},
          textDirection: s.textDirection,
          script: s.script,
          locale: s.locale,
          onTap: () {},
        ),
      ),
    );
  }

  Widget _bubbleStage() {
    final s = _sample;
    // Right to left, the first word is the rightmost.
    final place = rtl ? s.caption.length - 1 - s.selected : s.selected;
    final anchor = Rect.fromLTWH(
      _wordsStart + place * _wordWidth,
      _wordsTop,
      _wordWidth,
      TownHud.captionWordHeight,
    );
    return _stage(220, [
      PositionedDirectional(
        start: _pillStart,
        top: _pillTop,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: NocheColors.panel,
            border: Border.all(color: NocheColors.line),
            borderRadius: BorderRadius.circular(NocheSize.pillRadius),
          ),
          child: Padding(
            // 8 x 4 inside the 1 px border.
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 9,
              vertical: 5,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < s.caption.length; i++)
                  SizedBox(
                    width: _wordWidth,
                    height: TownHud.captionWordHeight,
                    child: TownCaptionWord(
                      text: s.caption[i],
                      selected: i == s.selected,
                      textDirection: s.textDirection,
                      script: s.script,
                      locale: s.locale,
                      onTap: () {},
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: TownWordMeaningBubble(
          anchor: anchor,
          word: s.caption[s.selected],
          meaning: s.meaning,
          textDirection: s.textDirection,
          script: s.script,
          locale: s.locale,
          meaningTextDirection: TextDirection.ltr,
          meaningLocale: const Locale('en'),
          onReplay: () {},
        ),
      ),
    ]);
  }

  Widget _trayStage() {
    Widget icon(NocheIconData data) =>
        NocheIcon(data, size: 40, color: NocheColors.text);
    return _stage(300, [
      PositionedDirectional(
        start: _table.left,
        top: _table.top,
        width: _table.width,
        height: _table.height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: NocheColors.chip,
            border: Border.all(color: NocheColors.bar),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Text(
              'side table',
              textDirection: TextDirection.ltr,
              style: NocheType.label.copyWith(color: NocheColors.label),
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: TownSurfaceTray(
          anchor: _table,
          semanticLabel: 'Side table',
          items: [
            TownSurfaceTrayItem(
              id: 'glass',
              icon: icon(TownIcons.hungry),
              semanticLabel: 'Empty glass',
              highlighted: true,
            ),
            TownSurfaceTrayItem(
              id: 'bottle',
              icon: icon(TownIcons.body),
              semanticLabel: 'Bottle',
            ),
            TownSurfaceTrayItem(
              id: 'letter',
              icon: icon(TownIcons.bills),
              semanticLabel: 'Letter',
              dimmed: true,
            ),
            TownSurfaceTrayItem(
              id: 'glasses',
              icon: icon(TownIcons.glasses),
              semanticLabel: 'Glasses',
              badge: const NocheNumberBadge(number: 2),
            ),
          ],
          onItemTap: (_) {},
          onDismiss: () {},
          onPutDown: () {},
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = _sample;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 24, 0),
          child: Text(
            s.pageTitle,
            textDirection: TextDirection.ltr,
            style: NocheType.pageTitle.copyWith(color: NocheColors.text),
          ),
        ),
        _caption('TOWN ROUND BUTTONS · GOAL RING 0, 2, 3 OF 3'),
        _buttons(),
        _caption('TOWN TOUCH RING'),
        _stage(160, const [
          Positioned.fill(child: TownTouchRing(position: Offset(120, 80))),
        ]),
        _caption('TOWN CAPTION WORDS · MEANING BUBBLE'),
        _bubbleStage(),
        _caption('TOWN CAPTION WORD · SYLLABLES, FIRST LIT'),
        _syllableWord(),
        _caption('TOWN SURFACE TRAY · PLACEHOLDER ICONS'),
        _trayStage(),
        const SizedBox(height: 24),
      ],
    );

    return Directionality(
      textDirection: s.textDirection,
      child: ColoredBox(
        color: NocheColors.ground,
        child: scrollable
            ? SafeArea(child: SingleChildScrollView(child: content))
            : content,
      ),
    );
  }
}
