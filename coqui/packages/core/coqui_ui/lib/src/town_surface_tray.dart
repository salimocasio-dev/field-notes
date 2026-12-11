/// The pop-up picker for small things clustered on a table or shelf.
library;

import 'dart:math' as math;

import 'package:coqui_ui/src/noche_icons.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:coqui_ui/src/town_hud_buttons.dart';
import 'package:coqui_ui/src/town_word_bubble.dart';
import 'package:material_ui/material_ui.dart';

/// One thing in a [TownSurfaceTray].
@immutable
class TownSurfaceTrayItem {
  const TownSurfaceTrayItem({
    required this.id,
    required this.icon,
    required this.semanticLabel,
    this.highlighted = false,
    this.dimmed = false,
    this.badge,
  });

  final String id;

  /// The picture, fitted into 40 x 40.
  final Widget icon;
  final String semanticLabel;

  /// Whether this is the thing to act on now (gold border and halo).
  final bool highlighted;

  /// Drawn faint; it can still be tapped.
  final bool dimmed;

  /// Drawn over the tile's top end corner.
  final Widget? badge;
}

/// Big tiles for the things on a surface, with an optional put-down slot.
///
/// It fills its parent: place it over the room with `Positioned.fill`. A touch
/// outside the card calls [onDismiss]. With a null onDismiss nothing but the
/// card takes touches. The card sits above [anchor] (below it when there is no
/// room), or at the bottom centre when there is none.
class TownSurfaceTray extends StatelessWidget {
  const TownSurfaceTray({
    super.key,
    required this.items,
    required this.onItemTap,
    this.onDismiss,
    this.anchor,
    this.onPutDown,
    this.putDownSemanticLabel = 'Put it here',
    this.putDownHighlighted = false,
    this.semanticLabel,
  });

  /// On the barrier behind the card, there only with an [onDismiss].
  static const barrierKey = ValueKey('nocheTownTrayBarrier');

  /// On the put-down slot.
  static const putDownKey = ValueKey('nocheTownTrayPutDown');

  /// On the tile of the item [id].
  static ValueKey<String> tileKey(String id) =>
      ValueKey('nocheTownTrayTile.$id');

  final List<TownSurfaceTrayItem> items;
  final ValueChanged<String>? onItemTap;
  final VoidCallback? onDismiss;

  /// The surface's rectangle, in the coordinates of the parent.
  final Rect? anchor;

  /// When set, an empty slot follows the tiles.
  final VoidCallback? onPutDown;
  final String putDownSemanticLabel;
  final bool putDownHighlighted;

  /// What a screen reader calls the whole card.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    Widget card = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      // Takes the touches on the card's own padding.
      onTap: () {},
      child: Container(
        padding: const EdgeInsetsDirectional.all(8),
        decoration: BoxDecoration(
          color: TownHud.trayFill,
          border: Border.all(color: NocheColors.line),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (final item in items) _tile(item),
            if (onPutDown != null) _putDown(),
          ],
        ),
      ),
    );
    if (semanticLabel != null) {
      card = Semantics(
        container: true,
        explicitChildNodes: true,
        label: semanticLabel,
        child: card,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        if (onDismiss case final dismiss?) _barrier(dismiss),
        CustomSingleChildLayout(delegate: _TrayLayout(anchor), child: card),
      ],
    );
  }

  Widget _barrier(VoidCallback dismiss) => Semantics(
    container: true,
    label: 'Close',
    button: true,
    onTap: dismiss,
    child: GestureDetector(
      key: barrierKey,
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: dismiss,
      child: const SizedBox.expand(),
    ),
  );

  Widget _tile(TownSurfaceTrayItem item) {
    final tap = onItemTap;
    return Pressable(
      key: tileKey(item.id),
      rimRadius: BorderRadius.circular(16),
      semanticLabel: item.semanticLabel,
      onPressed: tap == null ? null : () => tap(item.id),
      builder: (context, _) => Opacity(
        opacity: item.dimmed ? 0.45 : 1,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: TownHud.trayTile,
              height: TownHud.trayTile,
              alignment: AlignmentDirectional.center,
              decoration: BoxDecoration(
                color: NocheColors.chip,
                borderRadius: BorderRadius.circular(16),
                boxShadow: item.highlighted
                    ? const [
                        BoxShadow(color: NocheColors.callHalo, spreadRadius: 3),
                      ]
                    : null,
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: item.highlighted
                    ? Border.all(color: NocheColors.next, width: 2.5)
                    : Border.all(color: NocheColors.bar),
              ),
              child: SizedBox.square(
                dimension: 40,
                child: FittedBox(fit: BoxFit.contain, child: item.icon),
              ),
            ),
            if (item.badge != null)
              PositionedDirectional(top: -4, end: -4, child: item.badge!),
          ],
        ),
      ),
    );
  }

  Widget _putDown() => Pressable(
    key: putDownKey,
    rimRadius: BorderRadius.circular(16),
    semanticLabel: putDownSemanticLabel,
    onPressed: onPutDown,
    builder: (context, _) => Container(
      width: TownHud.trayTile,
      height: TownHud.trayTile,
      alignment: AlignmentDirectional.center,
      // The halo is a stroke outside the slot: a spread shadow would also
      // fill the slot, which stays clear.
      decoration: putDownHighlighted
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: NocheColors.callHalo,
                width: 3,
                strokeAlign: BorderSide.strokeAlignOutside,
              ),
            )
          : null,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: putDownHighlighted
            ? Border.all(color: NocheColors.next, width: 2.5)
            : Border.all(color: NocheColors.bar, width: 2),
      ),
      child: const NocheIcon(
        NocheIcons.plus,
        size: 24,
        color: NocheColors.label,
      ),
    ),
  );
}

class _TrayLayout extends SingleChildLayoutDelegate {
  const _TrayLayout(this.anchor);

  static const double _bottom = 16;

  final Rect? anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(0, constraints.maxWidth - 2 * TownHud.margin),
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final anchor = this.anchor;
    if (anchor == null) {
      return Offset(
        (size.width - childSize.width) / 2,
        size.height - _bottom - childSize.height,
      );
    }
    return townPopoverPlacementFor(
      anchor: anchor,
      popover: childSize,
      area: size,
    ).topLeft;
  }

  @override
  bool shouldRelayout(_TrayLayout oldDelegate) => oldDelegate.anchor != anchor;
}
