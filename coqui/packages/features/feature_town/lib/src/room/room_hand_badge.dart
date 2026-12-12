import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/house_door_icons.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// What the kid holds, over the caption at the bottom end of the screen: the
/// thing's picture in a 44 px disc, and a wordless drink/eat pictogram button
/// beside it while what is held can be consumed.
class RoomHandBadge extends StatelessWidget {
  const RoomHandBadge({
    super.key,
    required this.held,
    required this.pack,
    required this.sprite,
    required this.glowing,
    required this.onDrink,
    this.onTapBadge,
    this.reduceMotion = false,
  });

  final HeldItemView held;
  final TownPack pack;

  /// The held thing's picture; null shows a plain disc.
  final Sprite? sprite;

  /// Whether the script points at the badge (the glow of a hint).
  final bool glowing;

  /// Consumes (drinks or eats) what is held.
  final VoidCallback onDrink;

  /// Runs when the held-item disc itself is tapped (defaults to [onDrink]).
  final VoidCallback? onTapBadge;

  /// Disables the consume-button pulse animation when true.
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final label = pack.items[held.itemId]?.lemma ?? held.itemId;
    final onTapDisc = onTapBadge ?? onDrink;
    final item = Container(
      key: TownRoomKeys.handBadgeKey,
      width: TownHud.disc,
      height: TownHud.disc,
      alignment: AlignmentDirectional.center,
      decoration: BoxDecoration(
        color: TownHud.discFill,
        shape: BoxShape.circle,
        border: Border.all(
          color: glowing ? NocheColors.next : NocheColors.line,
          width: glowing ? 2.5 : 1,
        ),
        boxShadow: glowing
            ? const [BoxShadow(color: NocheColors.callHalo, spreadRadius: 3)]
            : null,
      ),
      child: sprite == null
          ? null
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 28, maxHeight: 28),
              child: Center(
                child: PixelView(
                  pixels: sprite!.px,
                  width: sprite!.w,
                  height: sprite!.h,
                ),
              ),
            ),
    );
    final isDrink =
        held.canDrink ||
        held.liquidId != null ||
        held.itemId == 'item_water' ||
        held.itemId == 'item_juice';
    final disc = Pressable(
      onPressed: onTapDisc,
      disc: true,
      rimInset: 0,
      semanticLabel: label,
      builder: (context, _) => item,
    );
    if (!held.canConsume) return disc;
    // When either tap consumes the item, offer a single labelled focus
    // target with the action glyph inset over the held item.
    final consume = _ConsumeActionButton(
      isDrink: isDrink,
      glowing: glowing,
      reduceMotion: reduceMotion,
      onPressed: onDrink,
      item: onTapBadge == null ? item : null,
    );
    if (onTapBadge == null) return consume;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [consume, const SizedBox(width: 8), disc],
    );
  }
}

class _ConsumeActionButton extends StatelessWidget {
  const _ConsumeActionButton({
    required this.isDrink,
    required this.glowing,
    required this.reduceMotion,
    required this.onPressed,
    this.item,
  });

  final bool isDrink;
  final bool glowing;
  final bool reduceMotion;
  final VoidCallback onPressed;
  final Widget? item;

  @override
  Widget build(BuildContext context) {
    final semantic = isDrink
        ? TownWording.drinkActionSemantic
        : TownWording.eatActionSemantic;
    final icon = isDrink ? HouseDoorIcons.frontGlass : TownIcons.hungry;
    final visual = item == null
        ? Container(
            width: TownHud.disc,
            height: TownHud.disc,
            alignment: AlignmentDirectional.center,
            decoration: BoxDecoration(
              color: glowing
                  ? NocheColors.chip.withValues(alpha: 0.96)
                  : NocheColors.panel.withValues(alpha: 0.92),
              shape: BoxShape.circle,
              border: Border.all(
                color: glowing ? NocheColors.next : NocheColors.line,
                width: glowing ? 2.5 : 1.5,
              ),
              boxShadow: glowing
                  ? const [
                      BoxShadow(color: NocheColors.callHalo, spreadRadius: 3),
                    ]
                  : null,
            ),
            child: NocheIcon(
              icon,
              size: 22,
              color: glowing ? NocheColors.next : NocheColors.text,
            ),
          )
        : Stack(
            alignment: AlignmentDirectional.center,
            children: [
              item!,
              PositionedDirectional(
                bottom: 0,
                end: 0,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: NocheColors.panel,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: NocheIcon(icon, size: 15, color: NocheColors.next),
                  ),
                ),
              ),
            ],
          );
    final button = Pressable(
      key: TownRoomKeys.heldDrinkActionKey,
      onPressed: onPressed,
      disc: true,
      rimInset: 2,
      semanticLabel: semantic,
      builder: (context, _) => SizedBox.square(
        dimension: NocheSize.touch,
        child: Center(child: visual),
      ),
    );
    if (glowing && !reduceMotion) {
      return _ConsumeButtonPulse(child: button);
    }
    return button;
  }
}

class _ConsumeButtonPulse extends StatefulWidget {
  const _ConsumeButtonPulse({required this.child});

  final Widget child;

  @override
  State<_ConsumeButtonPulse> createState() => _ConsumeButtonPulseState();
}

class _ConsumeButtonPulseState extends State<_ConsumeButtonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: TownMotion.guidedDoorPulse,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, child) =>
          Transform.scale(scale: 1.0 + 0.06 * _controller.value, child: child),
      child: widget.child,
    );
  }
}

/// The quiet-mode button docked at the bottom start while quiet mode is on, so
/// the learner can always turn it off.
class RoomQuietDock extends StatelessWidget {
  const RoomQuietDock({super.key, required this.onToggle});

  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => TownHudIconButton(
    buttonKey: TownRoomKeys.quietToggleKey,
    icon: NocheIcons.headphones,
    semanticLabel: TownWording.quietModeOnSemantic,
    active: true,
    toggled: true,
    onPressed: onToggle,
  );
}

/// The row above the caption: the quiet dock at the start, the hand badge at
/// the end.
class RoomCaptionAccessories extends StatelessWidget {
  const RoomCaptionAccessories({super.key, this.quietDock, this.handBadge});

  final Widget? quietDock;
  final Widget? handBadge;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [?quietDock, const Spacer(), ?handBadge],
    ),
  );
}
