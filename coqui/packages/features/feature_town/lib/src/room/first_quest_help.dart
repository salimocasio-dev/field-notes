import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/room/first_quest_tips.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// A second page of the existing task sheet. Closing either page returns
/// straight to the scene. Only Back returns to the tasks.
class QuestHelp extends StatefulWidget {
  const QuestHelp({
    super.key,
    required this.tips,
    required this.tasks,
    required this.close,
  });
  final FirstQuestTips tips;
  final Widget tasks;
  final VoidCallback close;

  @override
  State<QuestHelp> createState() => _QuestHelpState();
}

class _QuestHelpState extends State<QuestHelp> {
  bool _help = false;
  bool _reset = false;

  @override
  Widget build(BuildContext context) {
    final tips = widget.tips;
    final title = NocheType.rowTitle.copyWith(color: NocheColors.text);
    final border = Border.all(color: NocheColors.line);
    if (!_help) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          widget.tasks,
          const SizedBox(height: 12),
          _action(
            TownWording.howItWorks,
            () => setState(() => _help = true),
            Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: border,
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
              ),
              child: Row(
                children: [
                  Expanded(child: Text(TownWording.howItWorks, style: title)),
                  const RotatedBox(
                    quarterTurns: 2,
                    child: NocheIcon(
                      NocheIcons.back,
                      size: 18,
                      color: NocheColors.label,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _action(
              TownWording.backToTasks,
              () => setState(() => _help = false),
              const SizedBox.square(
                dimension: NocheSize.touch,
                child: Center(
                  child: NocheIcon(
                    NocheIcons.back,
                    size: 20,
                    color: NocheColors.text,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                TownWording.howItWorks,
                style: NocheType.sheetTitle.copyWith(color: NocheColors.text),
              ),
            ),
            _action(
              TownWording.closeLabel,
              widget.close,
              const SizedBox.square(
                dimension: NocheSize.touch,
                child: Center(
                  child: NocheIcon(
                    NocheIcons.close,
                    size: 24,
                    color: NocheColors.text,
                  ),
                ),
              ),
            ),
          ],
        ),
        for (final line in TownWording.instructions)
          Container(
            padding: const EdgeInsetsDirectional.symmetric(vertical: 9),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: NocheColors.line)),
            ),
            child: Text(
              line,
              style: NocheType.button.copyWith(
                color: NocheColors.text,
                height: 1.3,
              ),
            ),
          ),
        _action(
          TownWording.tipsWhilePlaying,
          () => setState(() {
            _reset = false;
            tips.setEnabled(!tips.enabled);
          }),
          Container(
            constraints: const BoxConstraints(minHeight: 60),
            child: Row(
              children: [
                Expanded(
                  child: Text(TownWording.tipsWhilePlaying, style: title),
                ),
                Container(
                  width: 46,
                  height: 26,
                  padding: const EdgeInsetsDirectional.all(3),
                  alignment: tips.enabled
                      ? AlignmentDirectional.centerEnd
                      : AlignmentDirectional.centerStart,
                  decoration: BoxDecoration(
                    color: tips.enabled ? NocheColors.next : NocheColors.line,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: tips.enabled
                          ? NocheColors.ground
                          : NocheColors.label,
                    ),
                    child: const SizedBox.square(dimension: 20),
                  ),
                ),
              ],
            ),
          ),
          toggled: tips.enabled,
        ),
        _action(
          _reset ? TownWording.showingAgain : TownWording.showAgain,
          () => setState(() {
            tips.showAgain();
            _reset = true;
          }),
          Container(
            constraints: const BoxConstraints(minHeight: NocheSize.touch),
            alignment: AlignmentDirectional.center,
            decoration: BoxDecoration(
              border: border,
              borderRadius: BorderRadius.circular(32),
            ),
            child: Text(
              _reset ? TownWording.showingAgain : TownWording.showAgain,
              style: title,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }

  Widget _action(
    String label,
    VoidCallback tap,
    Widget child, {
    bool? toggled,
  }) => Semantics(
    label: label,
    button: toggled == null,
    toggled: toggled,
    onTap: tap,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      child: child,
    ),
  );
}
