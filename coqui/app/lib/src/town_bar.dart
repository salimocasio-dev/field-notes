/// The bar over the Town: the language button, then the six parts.
library;

import 'dart:math' as math;

import 'package:app/src/shell_names.dart';
import 'package:app/src/town_runtime.dart';
import 'package:app/src/wording.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Stable widget keys for the Town host and its bar.
abstract final class TownHostKeys {
  /// The host once the Town is ready.
  static const ValueKey<String> screen = ValueKey<String>('town-host-screen');

  /// The bar, in every phase.
  static const ValueKey<String> bar = ValueKey<String>('town-bar');

  static const ValueKey<String> languageButton = ValueKey<String>(
    'town-language',
  );

  static ValueKey<String> languageOption(String code) =>
      ValueKey<String>('town-language-$code');

  /// A part's item: `library`, `words`, `review`, `speak`, `videos`, `me`.
  static ValueKey<String> part(String id) => ValueKey<String>('town-part-$id');

  static ValueKey<String> entryKey(String packCode, int generation) =>
      ValueKey<String>('town-entry:$packCode:$generation');
}

const double _height = 56;
const double _borderWidth = 1;
const double _iconSize = 22;

typedef _Part = ({String id, NocheIconData icon, String name, AppRoute route});

// The six parts, in the bar's order.
List<_Part> _parts(Language language, ShellNames names) {
  String tab(String id) =>
      language.tabNames[id] ?? Language.spanish.tabNames[id]!;
  return [
    (
      id: 'library',
      icon: NocheIcons.library,
      name: tab('library'),
      route: const TabRoute('library'),
    ),
    (
      id: 'words',
      icon: NocheIcons.words,
      name: tab('words'),
      route: const TabRoute('words'),
    ),
    (
      id: 'review',
      icon: NocheIcons.replay,
      name: names.review(language),
      route: const ReviewRoute(),
    ),
    (
      id: 'speak',
      icon: NocheIcons.mic,
      name: tab('speak'),
      route: const TabRoute('speak'),
    ),
    (
      id: 'videos',
      icon: NocheIcons.video,
      name: names.videos(language),
      route: const VideosRoute(),
    ),
    (
      id: 'me',
      icon: NocheIcons.me,
      name: tab('me'),
      route: const TabRoute('me'),
    ),
  ];
}

/// One row, always left to right: the language button, then the parts, named in [language]. All seven show side by
/// side from 360 logical pixels, each at least a touch target wide; on a narrower screen the row scrolls sideways.
class TownBar extends StatelessWidget {
  const TownBar({
    super.key,
    required this.packCode,
    required this.language,
    required this.names,
    required this.onLanguage,
    required this.onPart,
  });

  /// The pack shown (`es`, `fr`, `ar`).
  final String packCode;

  /// Whose names the parts carry.
  final Language language;

  /// The names [language]'s tab names do not have.
  final ShellNames names;

  /// A language was chosen in the menu.
  final ValueChanged<String> onLanguage;

  /// A part was touched.
  final ValueChanged<AppRoute> onPart;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Container(
      key: TownHostKeys.bar,
      height: _height,
      decoration: const BoxDecoration(
        color: NocheColors.ground,
        border: Border(
          bottom: BorderSide(color: NocheColors.line, width: _borderWidth),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final parts = _parts(language, names);
          // the language button is one target wide; the parts share the rest
          final width = math.max(
            NocheSize.touch,
            (constraints.maxWidth - NocheSize.touch) / parts.length,
          );
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                SizedBox(
                  width: NocheSize.touch,
                  height: _height - _borderWidth,
                  child: _LanguageMenu(
                    packCode: packCode,
                    onLanguage: onLanguage,
                  ),
                ),
                for (final part in parts)
                  SizedBox(
                    key: TownHostKeys.part(part.id),
                    width: width,
                    height: _height - _borderWidth,
                    child: _PartItem(
                      part: part,
                      language: language,
                      onPressed: () => onPart(part.route),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _PartItem extends StatelessWidget {
  const _PartItem({
    required this.part,
    required this.language,
    required this.onPressed,
  });

  final _Part part;
  final Language language;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    semanticLabel: part.name,
    builder: (context, pressed) {
      final color = pressed ? NocheColors.text : NocheColors.label;
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            NocheIcon(part.icon, size: _iconSize, color: color),
            const SizedBox(height: 4),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  part.name,
                  maxLines: 1,
                  softWrap: false,
                  textDirection: language.textDirection,
                  locale: Locale(language.code),
                  style: NocheType.forScript(
                    NocheType.tabLabel,
                    language.script,
                  ).copyWith(color: color),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _LanguageMenu extends StatelessWidget {
  const _LanguageMenu({required this.packCode, required this.onLanguage});

  final String packCode;
  final ValueChanged<String> onLanguage;

  @override
  Widget build(BuildContext context) {
    final current = townPackOptions.firstWhere(
      (o) => o.code == packCode,
      orElse: () => townPackOptions.first,
    );
    return MenuAnchor(
      alignmentOffset: const Offset(NocheSize.grid, NocheSize.grid / 2),
      style: MenuStyle(
        // flat, as every Noche surface: the line border sets it apart
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: const WidgetStatePropertyAll(NocheColors.panel),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        side: const WidgetStatePropertyAll(
          BorderSide(color: NocheColors.line, width: _borderWidth),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NocheSize.tileRadius),
          ),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsetsDirectional.symmetric(vertical: NocheSize.grid),
        ),
      ),
      menuChildren: [
        for (final option in townPackOptions)
          Semantics(
            selected: option.code == current.code,
            child: MenuItemButton(
              key: TownHostKeys.languageOption(option.code),
              onPressed: () => onLanguage(option.code),
              style: const ButtonStyle(
                foregroundColor: WidgetStatePropertyAll(NocheColors.text),
                minimumSize: WidgetStatePropertyAll(Size(168, NocheSize.touch)),
                padding: WidgetStatePropertyAll(
                  EdgeInsetsDirectional.symmetric(horizontal: 16),
                ),
              ),
              trailingIcon: option.code == current.code
                  ? const NocheIcon(
                      NocheIcons.check,
                      size: 18,
                      color: NocheColors.text,
                    )
                  : const SizedBox.square(dimension: 18),
              child: Text(
                option.englishName,
                style: NocheType.button.copyWith(color: NocheColors.text),
              ),
            ),
          ),
      ],
      builder: (context, menu, _) => Pressable(
        key: TownHostKeys.languageButton,
        semanticLabel: languageButtonLabel(current.englishName),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        builder: (context, _) => Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  current.shortLabel,
                  style: NocheType.labelStrong.copyWith(
                    color: NocheColors.text,
                  ),
                ),
                const SizedBox(width: 2),
                const NocheIcon(
                  NocheIcons.chevronDown,
                  size: 16,
                  color: NocheColors.text,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
