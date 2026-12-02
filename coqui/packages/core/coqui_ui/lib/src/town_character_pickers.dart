/// Accessible Noche-styled colour swatch and part pickers for the Town
/// Character Creator.
library;

import 'dart:ui' show SemanticsRole;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/src/noche_icons.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// One pigment swatch option in [CharacterSwatchBar].
@immutable
class CharacterSwatchOption {
  const CharacterSwatchOption({
    required this.id,
    required this.color,
    required this.semanticLabel,
  });

  final String id;
  final Color color;
  final String semanticLabel;
}

/// Curated character pigment swatches matching `TownPalettes` in `town_baker`.
///
/// These pigment values are strictly swatch fills (never UI surfaces or text);
/// all UI chrome, borders, rings, labels, and check marks use [NocheColors].
abstract final class TownCharacterSwatches {
  static const List<CharacterSwatchOption> skinTones = [
    CharacterSwatchOption(
      id: 'skin_light',
      color: Color(0xFFF2CDB4),
      semanticLabel: 'Light skin tone',
    ),
    CharacterSwatchOption(
      id: 'skin_warm',
      color: Color(0xFFE0AE86),
      semanticLabel: 'Warm skin tone',
    ),
    CharacterSwatchOption(
      id: 'skin_tan',
      color: Color(0xFFC48C62),
      semanticLabel: 'Tan skin tone',
    ),
    CharacterSwatchOption(
      id: 'skin_brown',
      color: Color(0xFF945E3C),
      semanticLabel: 'Brown skin tone',
    ),
    CharacterSwatchOption(
      id: 'skin_deep',
      color: Color(0xFF603A28),
      semanticLabel: 'Deep skin tone',
    ),
  ];

  static const List<CharacterSwatchOption> hairColors = [
    CharacterSwatchOption(
      id: 'hair_espresso',
      color: Color(0xFF38261E),
      semanticLabel: 'Espresso hair color',
    ),
    CharacterSwatchOption(
      id: 'hair_black',
      color: Color(0xFF22202A),
      semanticLabel: 'Black hair color',
    ),
    CharacterSwatchOption(
      id: 'hair_chestnut',
      color: Color(0xFF764228),
      semanticLabel: 'Chestnut hair color',
    ),
    CharacterSwatchOption(
      id: 'hair_auburn',
      color: Color(0xFFA4482C),
      semanticLabel: 'Auburn hair color',
    ),
    CharacterSwatchOption(
      id: 'hair_blonde',
      color: Color(0xFFDAB260),
      semanticLabel: 'Blonde hair color',
    ),
  ];

  static const List<CharacterSwatchOption> accentColors = [
    CharacterSwatchOption(
      id: 'accent_navy',
      color: Color(0xFF2C3C60),
      semanticLabel: 'Navy accent color',
    ),
    CharacterSwatchOption(
      id: 'accent_charcoal',
      color: Color(0xFF404452),
      semanticLabel: 'Charcoal accent color',
    ),
    CharacterSwatchOption(
      id: 'accent_khaki',
      color: Color(0xFFB0986E),
      semanticLabel: 'Khaki accent color',
    ),
    CharacterSwatchOption(
      id: 'accent_plum',
      color: Color(0xFF743C66),
      semanticLabel: 'Plum accent color',
    ),
    CharacterSwatchOption(
      id: 'accent_olive',
      color: Color(0xFF5C6C44),
      semanticLabel: 'Olive accent color',
    ),
  ];

  static const List<CharacterSwatchOption> primaryColors = [
    CharacterSwatchOption(
      id: 'shirt_teal',
      color: Color(0xFF2C989C),
      semanticLabel: 'Teal shirt color',
    ),
    CharacterSwatchOption(
      id: 'shirt_coral',
      color: Color(0xFFDE5C4E),
      semanticLabel: 'Coral shirt color',
    ),
    CharacterSwatchOption(
      id: 'shirt_gold',
      color: Color(0xFFE2B034),
      semanticLabel: 'Gold shirt color',
    ),
    CharacterSwatchOption(
      id: 'shirt_indigo',
      color: Color(0xFF4A5CB2),
      semanticLabel: 'Indigo shirt color',
    ),
    CharacterSwatchOption(
      id: 'shirt_sage',
      color: Color(0xFF609C68),
      semanticLabel: 'Sage shirt color',
    ),
  ];

  /// Looks up a swatch option across all curated character pigment groups.
  static CharacterSwatchOption? byId(String id) {
    for (final group in const [
      skinTones,
      hairColors,
      accentColors,
      primaryColors,
    ]) {
      for (final option in group) {
        if (option.id == id) return option;
      }
    }
    return null;
  }
}

TextDirection _resolveDirection(
  BuildContext context,
  LanguageDirection? languageDirection,
  TextDirection? textDirection,
) =>
    textDirection ??
    switch (languageDirection) {
      LanguageDirection.rtl => TextDirection.rtl,
      LanguageDirection.ltr => TextDirection.ltr,
      null => Directionality.maybeOf(context) ?? TextDirection.ltr,
    };

/// Accessible Noche pigment swatch selector with 48 x 48 circular touch targets.
class CharacterSwatchBar extends StatelessWidget {
  const CharacterSwatchBar({
    super.key,
    required this.options,
    required this.selectedId,
    required this.onSelected,
    this.label,
    this.script = 'Latn',
    this.languageDirection,
    this.textDirection,
    this.locale,
    this.semanticLabel,
  }) : assert(
         languageDirection == null || textDirection == null,
         'Pass either languageDirection or textDirection, not both.',
       );

  /// Deterministic widget key for swatch [id].
  static Key optionKey(String id) => ValueKey<String>('character_swatch:$id');

  final List<CharacterSwatchOption> options;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final String? label;
  final String script;
  final LanguageDirection? languageDirection;
  final TextDirection? textDirection;
  final Locale? locale;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final resolvedDir = _resolveDirection(
      context,
      languageDirection,
      textDirection,
    );
    final headingStyle = NocheType.forScript(
      NocheType.label,
      script,
    ).copyWith(color: NocheColors.label);

    return Directionality(
      textDirection: resolvedDir,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null) ...[
            ExcludeSemantics(
              child: Text(
                script == 'Latn' ? label!.toUpperCase() : label!,
                textDirection: resolvedDir,
                textAlign: TextAlign.start,
                locale: locale,
                style: headingStyle,
              ),
            ),
            const SizedBox(height: NocheSize.grid),
          ],
          Semantics(
            container: true,
            role: SemanticsRole.radioGroup,
            label: semanticLabel ?? label,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: NocheColors.panel,
                border: Border.all(color: NocheColors.line, width: 1),
                borderRadius: BorderRadius.circular(NocheSize.tileRadius),
              ),
              child: Padding(
                padding: const EdgeInsetsDirectional.all(NocheSize.grid),
                child: Wrap(
                  spacing: NocheSize.grid,
                  runSpacing: NocheSize.grid,
                  children: [
                    for (final option in options)
                      _buildSwatch(
                        option: option,
                        isSelected: option.id == selectedId,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSwatch({
    required CharacterSwatchOption option,
    required bool isSelected,
  }) {
    return Pressable(
      key: optionKey(option.id),
      disc: true,
      selected: isSelected,
      semanticLabel: option.semanticLabel,
      onPressed: () => onSelected(option.id),
      builder: (context, _) => SizedBox.square(
        dimension: NocheSize.touch,
        child: Stack(
          alignment: AlignmentDirectional.center,
          children: [
            if (isSelected)
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: NocheColors.ground,
                  shape: BoxShape.circle,
                  border: Border.all(color: NocheColors.text, width: 2),
                ),
              ),
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: option.color,
                shape: BoxShape.circle,
                border: Border.all(color: NocheColors.line, width: 1.5),
              ),
            ),
            if (isSelected)
              Align(
                alignment: AlignmentDirectional.bottomEnd,
                child: Container(
                  width: 16,
                  height: 16,
                  alignment: AlignmentDirectional.center,
                  decoration: const BoxDecoration(
                    color: NocheColors.text,
                    shape: BoxShape.circle,
                  ),
                  child: const NocheIcon(
                    NocheIcons.check,
                    size: 10,
                    strokeWidth: 3,
                    color: NocheColors.ground,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Logical part category for [CharacterPartPicker].
enum CharacterPartCategory { body, hairStyle, gear }

/// One character part or gear option inside [CharacterPartPicker].
@immutable
class CharacterPartOption {
  const CharacterPartOption({
    required this.id,
    required this.label,
    this.icon,
    this.preview,
    this.semanticLabel,
  });

  final String id;
  final String label;
  final NocheIconData? icon;
  final Widget? preview;
  final String? semanticLabel;
}

/// Accessible single-select or multi-select Noche picker for Character Creator
/// body, hair style, and gear options.
class CharacterPartPicker extends StatelessWidget {
  const CharacterPartPicker({
    super.key,
    required this.options,
    required String this.selectedId,
    required ValueChanged<String> this.onSelected,
    this.label,
    this.category,
    this.script = 'Latn',
    this.languageDirection,
    this.textDirection,
    this.locale,
    this.semanticLabel,
  }) : _multi = false,
       selectedIds = const {},
       onToggled = null,
       assert(
         languageDirection == null || textDirection == null,
         'Pass either languageDirection or textDirection, not both.',
       );

  /// Multi-select variant (e.g. wearable gear accessories).
  const CharacterPartPicker.multi({
    super.key,
    required this.options,
    required this.selectedIds,
    required ValueChanged<String> this.onToggled,
    this.label,
    this.category,
    this.script = 'Latn',
    this.languageDirection,
    this.textDirection,
    this.locale,
    this.semanticLabel,
  }) : _multi = true,
       selectedId = null,
       onSelected = null,
       assert(
         languageDirection == null || textDirection == null,
         'Pass either languageDirection or textDirection, not both.',
       );

  /// Deterministic widget key for part [id].
  static Key optionKey(String id) => ValueKey<String>('character_part:$id');

  final List<CharacterPartOption> options;
  final String? selectedId;
  final ValueChanged<String>? onSelected;
  final Set<String> selectedIds;
  final ValueChanged<String>? onToggled;
  final String? label;
  final CharacterPartCategory? category;
  final String script;
  final LanguageDirection? languageDirection;
  final TextDirection? textDirection;
  final Locale? locale;
  final String? semanticLabel;
  final bool _multi;

  @override
  Widget build(BuildContext context) {
    final resolvedDir = _resolveDirection(
      context,
      languageDirection,
      textDirection,
    );
    final headingStyle = NocheType.forScript(
      NocheType.label,
      script,
    ).copyWith(color: NocheColors.label);

    final wrap = Wrap(
      spacing: NocheSize.grid,
      runSpacing: NocheSize.grid,
      children: [
        for (final option in options)
          _buildTile(
            option: option,
            isSelected: _multi
                ? selectedIds.contains(option.id)
                : option.id == selectedId,
            resolvedDir: resolvedDir,
          ),
      ],
    );

    return Directionality(
      textDirection: resolvedDir,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null) ...[
            ExcludeSemantics(
              child: Text(
                script == 'Latn' ? label!.toUpperCase() : label!,
                textDirection: resolvedDir,
                textAlign: TextAlign.start,
                locale: locale,
                style: headingStyle,
              ),
            ),
            const SizedBox(height: NocheSize.grid),
          ],
          Semantics(
            container: true,
            role: _multi ? null : SemanticsRole.radioGroup,
            label: semanticLabel ?? label,
            child: wrap,
          ),
        ],
      ),
    );
  }

  Widget _buildTile({
    required CharacterPartOption option,
    required bool isSelected,
    required TextDirection resolvedDir,
  }) {
    final bgColor = isSelected ? NocheColors.text : NocheColors.panel;
    final borderColor = isSelected ? NocheColors.text : NocheColors.line;
    final borderWidth = isSelected ? 2.0 : 1.0;
    final fgColor = isSelected ? NocheColors.ground : NocheColors.text;
    final iconColor = isSelected ? NocheColors.ground : NocheColors.label;
    final labelStyle = NocheType.forScript(
      isSelected ? NocheType.buttonStrong : NocheType.button,
      script,
    ).copyWith(color: fgColor);

    return Pressable(
      key: optionKey(option.id),
      selected: isSelected,
      semanticLabel: option.semanticLabel ?? option.label,
      onPressed: () => (_multi ? onToggled! : onSelected!)(option.id),
      builder: (context, _) => ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: NocheSize.touch,
          minHeight: NocheSize.touch,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bgColor,
            border: Border.all(color: borderColor, width: borderWidth),
            borderRadius: BorderRadius.circular(NocheSize.tileRadius),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (option.preview != null) ...[
                  option.preview!,
                  const SizedBox(width: NocheSize.grid),
                ] else if (option.icon != null) ...[
                  NocheIcon(option.icon!, size: 20, color: iconColor),
                  const SizedBox(width: NocheSize.grid),
                ],
                Text(
                  option.label,
                  maxLines: 1,
                  softWrap: false,
                  textDirection: resolvedDir,
                  textAlign: TextAlign.start,
                  locale: locale,
                  style: labelStyle,
                ),
                if (isSelected) ...[
                  const SizedBox(width: NocheSize.grid),
                  const NocheIcon(
                    NocheIcons.check,
                    size: 16,
                    color: NocheColors.ground,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
