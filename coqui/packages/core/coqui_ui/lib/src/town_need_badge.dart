/// Wordless, high-contrast 48 px need-area icon badge for Town map buildings.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/src/noche_icons.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:coqui_ui/src/town_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Qualitative need-area badge shown on Town map buildings without numbers,
/// progress bars, or visible text.
class TownNeedBadge extends StatelessWidget {
  const TownNeedBadge({
    super.key,
    required this.area,
    this.severity = NeedSeverity.medium,
    this.onPressed,
    this.selected = false,
    this.semanticLabel,
  });

  final NeedArea area;
  final NeedSeverity severity;
  final VoidCallback? onPressed;
  final bool selected;
  final String? semanticLabel;

  /// Maps a [NeedArea] to its wordless [TownIcons] icon.
  static NocheIconData iconFor(NeedArea area) => switch (area) {
    NeedArea.hungry => TownIcons.hungry,
    NeedArea.tired => TownIcons.tired,
    NeedArea.messyHome => TownIcons.messyHome,
    NeedArea.bills => TownIcons.bills,
    NeedArea.lonely => TownIcons.lonely,
  };

  /// Calm English accessibility label for [area] (used only in `Semantics`).
  static String defaultSemanticLabel(NeedArea area) => switch (area) {
    NeedArea.hungry => 'Food need',
    NeedArea.tired => 'Rest need',
    NeedArea.messyHome => 'Home tidy need',
    NeedArea.bills => 'Bills need',
    NeedArea.lonely => 'Social need',
  };

  /// Noche colour tokens and halo flag for [severity].
  static ({Color fill, Color border, Color icon, bool halo}) paletteFor(
    NeedSeverity severity,
  ) => switch (severity) {
    NeedSeverity.low => (
      fill: NocheColors.panel,
      border: NocheColors.dimLine,
      icon: NocheColors.text,
      halo: false,
    ),
    NeedSeverity.medium => (
      fill: NocheColors.panel,
      border: NocheColors.listening,
      icon: NocheColors.listening,
      halo: false,
    ),
    NeedSeverity.high => (
      fill: NocheColors.next,
      border: NocheColors.ground,
      icon: NocheColors.onAccent,
      halo: true,
    ),
    NeedSeverity.none => (
      fill: NocheColors.panel,
      border: NocheColors.line,
      icon: NocheColors.label,
      halo: false,
    ),
  };

  @override
  Widget build(BuildContext context) {
    if (severity == NeedSeverity.none) {
      return const SizedBox.shrink();
    }

    final palette = paletteFor(severity);
    final borderWidth = severity == NeedSeverity.low ? 2.0 : 2.5;
    final label = semanticLabel ?? defaultSemanticLabel(area);

    final inner = Container(
      width: 42,
      height: 42,
      alignment: AlignmentDirectional.center,
      decoration: BoxDecoration(
        color: palette.fill,
        shape: BoxShape.circle,
        border: Border.all(color: palette.border, width: borderWidth),
      ),
      child: NocheIcon(iconFor(area), size: 22, color: palette.icon),
    );

    final badge = Container(
      width: NocheSize.touch,
      height: NocheSize.touch,
      alignment: AlignmentDirectional.center,
      decoration: palette.halo
          ? const BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: NocheColors.callHalo, spreadRadius: 3),
              ],
            )
          : null,
      foregroundDecoration: selected
          ? BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: NocheColors.text, width: 2),
            )
          : null,
      child: inner,
    );

    if (onPressed != null) {
      return Pressable(
        onPressed: onPressed,
        disc: true,
        semanticLabel: label,
        selected: selected ? true : null,
        builder: (context, _) => badge,
      );
    }

    return Semantics(
      image: true,
      label: label,
      child: ExcludeSemantics(child: badge),
    );
  }
}
