/// The two chips over the top of the Town (`Noche-Mapa.dc.html`): the language, which opens the languages sheet, and
/// the streak.
library;

import 'dart:async';

import 'package:app/src/wording.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:material_ui/material_ui.dart';

/// Stable widget keys of the home chips.
abstract final class HomeChipKeys {
  static const ValueKey<String> language = ValueKey('home-language-chip');
  static const ValueKey<String> streak = ValueKey('home-streak-chip');
}

/// Distance of the chips from the top and the sides of the home tab.
const double _inset = 16;

/// What the chips cover of the top of the home tab, with a grid under them: what is below keeps its controls clear.
const double homeChipsClearance = _inset + NocheSize.touch + NocheSize.grid;

/// One row, 48 high: the language pill at the start, the streak pill (only with a streak) at the end. Each is no wider
/// than half the row, and its words shrink to fit it.
class HomeChips extends StatefulWidget {
  const HomeChips({super.key, required this.services});

  /// The language's own store, the navigator and the haptics.
  final Services services;

  @override
  State<HomeChips> createState() => _HomeChipsState();
}

class _HomeChipsState extends State<HomeChips> {
  StreamSubscription<void>? _changes;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    unawaited(_changes?.cancel());
    _changes = widget.services.progress.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(HomeChips oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.services.progress, widget.services.progress)) {
      _listen();
    }
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  void _openLanguages() {
    widget.services.haptics.tick();
    widget.services.nav.go(const LanguagesRoute());
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.services.progress;
    final name = widget.services.course.language.englishName;
    final level = progress.cefrLevel;
    final streak = progress.streak;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(_inset, _inset, _inset, 0),
      child: SizedBox(
        height: NocheSize.touch,
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Pressable(
                  key: HomeChipKeys.language,
                  onPressed: _openLanguages,
                  semanticLabel: languagePillLabel(name, level),
                  builder: (context, _) => _Pill(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 12, 0),
                    children: [
                      Text(
                        name,
                        style: NocheType.buttonStrong.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                      const SizedBox(width: NocheSize.grid),
                      Text(
                        level,
                        style: NocheType.button.copyWith(
                          fontWeight: FontWeight.w500,
                          color: NocheColors.label,
                        ),
                      ),
                      const SizedBox(width: NocheSize.grid),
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
            const SizedBox(width: NocheSize.grid),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: streak <= 0
                    ? const SizedBox.shrink()
                    : Semantics(
                        key: HomeChipKeys.streak,
                        label: streakPillLabel(streak),
                        readOnly: true,
                        child: ExcludeSemantics(
                          child: _Pill(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              12,
                              0,
                              16,
                              0,
                            ),
                            children: [
                              const NocheIcon(
                                NocheIcons.flame,
                                size: 18,
                                color: NocheColors.next,
                              ),
                              const SizedBox(width: NocheSize.grid),
                              Text(
                                streakLabel(streak),
                                style: NocheType.button.copyWith(
                                  color: NocheColors.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A 48-high pill on the panel colour, drawn as the map's chips are.
class _Pill extends StatelessWidget {
  const _Pill({required this.padding, required this.children});

  final EdgeInsetsDirectional padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    height: NocheSize.touch,
    padding: padding,
    decoration: BoxDecoration(
      color: NocheColors.panel,
      border: Border.all(color: NocheColors.line, width: 1),
      borderRadius: BorderRadius.circular(NocheSize.pillRadius),
    ),
    // as wide as its words, and never wider than its place: large text on a
    // narrow screen shrinks
    child: Center(
      widthFactor: 1,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    ),
  );
}
