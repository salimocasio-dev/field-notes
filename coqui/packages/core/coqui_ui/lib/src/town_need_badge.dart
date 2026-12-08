/// Wordless, high-contrast 48 px need-area icon badge for Town map buildings.
library;

import 'package:coqui_ui/src/noche_icons.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:coqui_ui/src/town_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The need areas [TownNeedBadge] can draw, without any Coquí contract type.
enum TownNeedKind { hungry, tired, messyHome, bills, lonely }

/// How strong a need is, without any Coquí contract type. [none] draws nothing.
enum TownNeedLevel { none, low, medium, high }

/// Qualitative need-area badge shown on Town map buildings without numbers,
/// progress bars, or visible text.
class TownNeedBadge extends StatelessWidget {
  /// A badge for [kind] at [level].
  const TownNeedBadge.forKind({
    super.key,
    required this.kind,
    this.level = TownNeedLevel.medium,
    this.onPressed,
    this.selected = false,
    this.semanticLabel,
  });

  /// The need area drawn.
  final TownNeedKind kind;

  /// How strong the need is.
  final TownNeedLevel level;
  final VoidCallback? onPressed;
  final bool selected;
  final String? semanticLabel;

  /// Maps a [TownNeedKind] to its wordless [TownIcons] icon.
  static NocheIconData iconFor(TownNeedKind kind) => switch (kind) {
    TownNeedKind.hungry => TownIcons.hungry,
    TownNeedKind.tired => TownIcons.tired,
    TownNeedKind.messyHome => TownIcons.messyHome,
    TownNeedKind.bills => TownIcons.bills,
    TownNeedKind.lonely => TownIcons.lonely,
  };

  /// Calm English accessibility label for [kind] (used only in `Semantics`).
  static String defaultSemanticLabel(TownNeedKind kind) => switch (kind) {
    TownNeedKind.hungry => 'Food need',
    TownNeedKind.tired => 'Rest need',
    TownNeedKind.messyHome => 'Home tidy need',
    TownNeedKind.bills => 'Bills need',
    TownNeedKind.lonely => 'Social need',
  };

  /// Noche colour tokens and halo flag for [level].
  static ({Color fill, Color border, Color icon, bool halo}) paletteFor(
    TownNeedLevel level,
  ) => switch (level) {
    TownNeedLevel.low => (
      fill: NocheColors.panel,
      border: NocheColors.dimLine,
      icon: NocheColors.text,
      halo: false,
    ),
    TownNeedLevel.medium => (
      fill: NocheColors.panel,
      border: NocheColors.listening,
      icon: NocheColors.listening,
      halo: false,
    ),
    TownNeedLevel.high => (
      fill: NocheColors.next,
      border: NocheColors.ground,
      icon: NocheColors.onAccent,
      halo: true,
    ),
    TownNeedLevel.none => (
      fill: NocheColors.panel,
      border: NocheColors.line,
      icon: NocheColors.label,
      halo: false,
    ),
  };

  @override
  Widget build(BuildContext context) {
    if (level == TownNeedLevel.none) {
      return const SizedBox.shrink();
    }

    final palette = paletteFor(level);
    final borderWidth = level == TownNeedLevel.low ? 2.0 : 2.5;
    final label = semanticLabel ?? defaultSemanticLabel(kind);

    final inner = Container(
      width: 42,
      height: 42,
      alignment: AlignmentDirectional.center,
      decoration: BoxDecoration(
        color: palette.fill,
        shape: BoxShape.circle,
        border: Border.all(color: palette.border, width: borderWidth),
      ),
      child: NocheIcon(iconFor(kind), size: 22, color: palette.icon),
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
