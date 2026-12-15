/// [NocheTag] gallery board: the five states with an icon, name only and icon
/// only, the three ways a name grows, and a name too long for the chip, on a
/// 390-wide phone column, start to end or end to start.
///
/// The English captions are gallery-only. The Spanish and Arabic names below are
/// placeholder preview data only, not course data.
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'language_samples.dart';

// A sofa, copied from the Town's room icons, so the board needs no feature.
const NocheIconData _sampleRoomIcon = NocheIconData([
  NocheIconShape('M5 10V7A2 2 0 0 1 7 5H17A2 2 0 0 1 19 7V10'),
  NocheIconShape('M4 10H20V16H4Z'),
  NocheIconShape('M6 16V19M18 16V19'),
]);

typedef _TagSample = ({LanguageSample language, String name, String longName});

final _TagSample _latinSample = (
  language: spanishSample,
  name: 'La sala',
  longName: 'La habitación de los abuelos',
);

// NOT CHECKED BY AN ARABIC SPEAKER. Sample Arabic for RTL dev preview and tests only; not course data.
final _TagSample _arabicSample = (
  language: nocheDevArabicSample,
  name: 'الصالة',
  longName: 'غرفة الجد والجدة الكبيرة',
);

const double _width = 390;
const double _guideWidth = 192;

/// Phone-sized showcase of every [NocheTag] state.
class NocheTagBoard extends StatelessWidget {
  const NocheTagBoard({super.key, required this.rtl});

  /// The key of the board's repaint boundary, for the golden.
  static const Key boardKey = ValueKey('noche-tag-board');

  final bool rtl;

  _TagSample get _sample => rtl ? _arabicSample : _latinSample;

  static const _states = [
    NocheTagState.rest,
    NocheTagState.named,
    NocheTagState.next,
    NocheTagState.here,
    NocheTagState.locked,
  ];

  Widget _caption(String text) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(24, 20, 24, 8),
    child: Text(
      text,
      textDirection: TextDirection.ltr,
      style: NocheType.label.copyWith(color: NocheColors.label),
    ),
  );

  Widget _small(String text) => Text(
    text,
    textDirection: TextDirection.ltr,
    style: NocheType.label.copyWith(color: NocheColors.label),
  );

  NocheTag _tag(
    NocheTagState state, {
    bool icon = true,
    bool name = true,
    String? text,
    NocheTagGrow grow = NocheTagGrow.end,
  }) {
    final s = _sample;
    return NocheTag(
      state: state,
      icon: icon ? _sampleRoomIcon : null,
      name: name ? (text ?? s.name) : null,
      script: s.language.script,
      locale: s.language.locale,
      growToward: grow,
      onPressed: () {},
    );
  }

  Widget _row(String label, Widget tag) => Padding(
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 24),
    child: Row(
      children: [
        SizedBox(width: 72, child: _small(label)),
        tag,
      ],
    ),
  );

  Widget _stateRows({required bool icon, required bool name}) => Column(
    children: [
      for (final state in _states)
        _row(state.name, _tag(state, icon: icon, name: name)),
    ],
  );

  /// The tag in a 192 x 48 guide, aligned as its parent should align it.
  Widget _guide(NocheTagGrow grow, NocheTagState state) => Padding(
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 24, vertical: 4),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: SizedBox(
        width: _guideWidth,
        height: NocheSize.touch,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: NocheColors.line),
          ),
          child: Align(
            alignment: NocheTag.anchorFor(grow),
            child: _tag(state, grow: grow),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = _sample;
    return RepaintBoundary(
      key: boardKey,
      child: Directionality(
        textDirection: s.language.textDirection,
        child: ColoredBox(
          color: NocheColors.ground,
          child: SizedBox(
            width: _width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _caption('ICON + NAME'),
                _stateRows(icon: true, name: true),
                _caption('NAME ONLY'),
                _stateRows(icon: false, name: true),
                _caption('ICON ONLY'),
                _stateRows(icon: true, name: false),
                _caption('GROW TOWARD · REST, THEN NAMED'),
                for (final grow in NocheTagGrow.values) ...[
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 24, 0),
                    child: _small(grow.name),
                  ),
                  _guide(grow, NocheTagState.rest),
                  _guide(grow, NocheTagState.named),
                ],
                _caption('LONG NAME · 176 PX, ELLIPSIS'),
                _row('named', _tag(NocheTagState.named, text: s.longName)),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
