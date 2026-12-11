import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/room/room_hud_focus.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Wordless nod (`'yes'`) and polite-decline (`'no'`) 56x56 pictogram buttons
/// docked in the caption control row for binary `elige` choices.
class RoomChoiceDock extends StatelessWidget {
  const RoomChoiceDock({super.key, required this.onPickChoice});

  /// Called with `'yes'` or `'no'`.
  final ValueChanged<String>? onPickChoice;

  static const double buttonSize = 56;

  /// Clean 24x24 nod/affirm checkmark pictogram.
  static const NocheIconData nodIcon = NocheIconData([
    NocheIconShape('M5 12.5L9.8 17.3L19 7.5'),
  ], strokeWidth: 2.5);

  /// Clean 24x24 polite-decline cross pictogram.
  static const NocheIconData declineIcon = NocheIconData([
    NocheIconShape('M6.5 6.5L17.5 17.5'),
    NocheIconShape('M17.5 6.5L6.5 17.5'),
  ], strokeWidth: 2.5);

  /// Builds the 56x56 wordless nod (`'yes'`) pictogram button.
  static Widget nodButton({ValueChanged<String>? onPickChoice}) =>
      _ChoicePictogramButton(
        buttonKey: TownRoomKeys.choiceDockNodKey,
        icon: nodIcon,
        iconColor: NocheColors.right,
        borderColor: NocheColors.right,
        fillColor: NocheColors.chip.withValues(alpha: 0.94),
        semanticLabel: TownWording.choiceNodSemantic,
        onPressed: onPickChoice == null ? null : () => onPickChoice('yes'),
      );

  /// Builds the 56x56 wordless polite-decline (`'no'`) pictogram button.
  static Widget declineButton({ValueChanged<String>? onPickChoice}) =>
      _ChoicePictogramButton(
        buttonKey: TownRoomKeys.choiceDockDeclineKey,
        icon: declineIcon,
        iconColor: NocheColors.text,
        borderColor: NocheColors.line,
        fillColor: NocheColors.panel.withValues(alpha: 0.92),
        semanticLabel: TownWording.choiceDeclineSemantic,
        onPressed: onPickChoice == null ? null : () => onPickChoice('no'),
      );

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    runSpacing: 8,
    children: [
      nodButton(onPickChoice: onPickChoice),
      declineButton(onPickChoice: onPickChoice),
    ],
  );
}

class _ChoicePictogramButton extends StatelessWidget {
  const _ChoicePictogramButton({
    required this.buttonKey,
    required this.icon,
    required this.iconColor,
    required this.borderColor,
    required this.fillColor,
    required this.semanticLabel,
    required this.onPressed,
  });

  final Key buttonKey;
  final NocheIconData icon;
  final Color iconColor;
  final Color borderColor;
  final Color fillColor;
  final String semanticLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return RoomHudFocus(
      onActivate: onPressed,
      circular: true,
      inset: 0,
      child: Semantics(
        button: true,
        label: semanticLabel,
        excludeSemantics: true,
        onTap: onPressed,
        child: GestureDetector(
          key: buttonKey,
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Container(
            width: RoomChoiceDock.buttonSize,
            height: RoomChoiceDock.buttonSize,
            alignment: AlignmentDirectional.center,
            decoration: BoxDecoration(
              color: fillColor,
              shape: BoxShape.circle,
              border: Border.all(color: borderColor, width: 1.5),
            ),
            child: NocheIcon(icon, size: 24, color: iconColor),
          ),
        ),
      ),
    );
  }
}
