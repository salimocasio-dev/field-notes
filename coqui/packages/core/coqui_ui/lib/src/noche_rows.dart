/// Noche list rows: the full-width switch row and the section label.
library;

import 'package:coqui_ui/src/noche_motion.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// Full-width toggle row (`Noche-Lector-Aa.dc.html`): 52 high, label `rowTitle`
/// weight 600 size 15 at start, 52 by 32 switch at end (on: `text` track,
/// `ground` 24 knob; off: `line` track, `label` 24 knob).
class NocheSwitchRow extends StatelessWidget {
  const NocheSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.showTopBorder = true,
    this.borderColor = NocheColors.line,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool showTopBorder;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    final titleStyle = NocheType.rowTitle.copyWith(
      fontWeight: FontWeight.w600,
      fontSize: 15,
      height: 20 / 15,
      color: enabled ? NocheColors.text : NocheColors.label,
    );
    final subtitleStyle = NocheType.bodySmall.copyWith(
      fontSize: 12,
      height: 16 / 12,
      color: NocheColors.label,
    );

    return Pressable(
      onPressed: enabled ? () => onChanged!(!value) : null,
      semanticLabel: subtitle == null ? label : '$label. $subtitle',
      selected: value,
      builder: (context, _) {
        final motion = NocheMotion.of(context);
        return Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 52),
          padding: subtitle == null
              ? EdgeInsetsDirectional.zero
              : const EdgeInsetsDirectional.symmetric(vertical: 8),
          decoration: showTopBorder
              ? BoxDecoration(
                  border: Border(top: BorderSide(color: borderColor, width: 1)),
                )
              : null,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: titleStyle),
                    if (subtitle != null) Text(subtitle!, style: subtitleStyle),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              AnimatedContainer(
                key: const ValueKey('noche_switch_track'),
                duration: motion.quick,
                curve: motion.enter,
                width: 52,
                height: 32,
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: value ? NocheColors.text : NocheColors.line,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: AnimatedAlign(
                  duration: motion.reduced ? Duration.zero : motion.move,
                  curve: motion.travel,
                  alignment: value
                      ? AlignmentDirectional.centerEnd
                      : AlignmentDirectional.centerStart,
                  child: AnimatedContainer(
                    key: const ValueKey('noche_switch_knob'),
                    duration: motion.quick,
                    curve: motion.enter,
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: value ? NocheColors.ground : NocheColors.label,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Uppercase section label (`NocheType.label` in `NocheColors.label`), 16 px
/// above the content it names by default.
class NocheSectionLabel extends StatelessWidget {
  const NocheSectionLabel(
    this.text, {
    super.key,
    this.color = NocheColors.label,
    this.bottomGap = 16,
    this.trailing,
    this.script = 'Latn',
    this.locale,
  });

  final String text;
  final Color color;
  final double bottomGap;
  final Widget? trailing;
  final String script;
  final Locale? locale;

  @override
  Widget build(BuildContext context) {
    final style = NocheType.forScript(
      NocheType.label,
      script,
    ).copyWith(color: color);
    final labelWidget = Text(text.toUpperCase(), locale: locale, style: style);
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: bottomGap),
      child: trailing == null
          ? Align(
              alignment: AlignmentDirectional.centerStart,
              child: labelWidget,
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: labelWidget),
                const SizedBox(width: NocheSize.grid),
                trailing!,
              ],
            ),
    );
  }
}
