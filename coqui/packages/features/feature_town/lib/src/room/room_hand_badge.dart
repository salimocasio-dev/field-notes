import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_hud_focus.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// What the kid holds, over the caption at the bottom end of the screen: the
/// thing's picture in a 44 px disc, and a drink pill beside it while what is
/// held can be drunk. There is no put-down button: the tray's slot does that.
class RoomHandBadge extends StatelessWidget {
  const RoomHandBadge({
    super.key,
    required this.held,
    required this.pack,
    required this.sprite,
    required this.glowing,
    required this.onDrink,
    this.onTapBadge,
  });

  final HeldItemView held;
  final TownPack pack;

  /// The held thing's picture; null shows a plain disc.
  final Sprite? sprite;

  /// Whether the script points at the badge (the glow of a hint).
  final bool glowing;

  /// Drinks what is held.
  final VoidCallback onDrink;

  /// Runs when the held-item disc itself is tapped (defaults to [onDrink]).
  final VoidCallback? onTapBadge;

  @override
  Widget build(BuildContext context) {
    final label = pack.items[held.itemId]?.lemma ?? held.itemId;
    final onTapDisc = onTapBadge ?? onDrink;
    final disc = RoomHudFocus(
      onActivate: onTapDisc,
      circular: true,
      inset: 0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTapDisc,
        child: Semantics(
          button: true,
          label: label,
          onTap: onTapDisc,
          child: ExcludeSemantics(
            child: Container(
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
                    ? const [
                        BoxShadow(color: NocheColors.callHalo, spreadRadius: 3),
                      ]
                    : null,
              ),
              child: sprite == null
                  ? null
                  : ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: 28,
                        maxHeight: 28,
                      ),
                      child: Center(
                        child: PixelView(
                          pixels: sprite!.px,
                          width: sprite!.w,
                          height: sprite!.h,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (held.canDrink) ...[
          RoomHudFocus(
            onActivate: onDrink,
            circular: false,
            radius: 24,
            inset: 0,
            child: NochePill.selected(
              key: TownRoomKeys.heldDrinkActionKey,
              label:
                  pack.signs['town_held_drink'] ??
                  TownWording.drinkActionButton,
              semanticLabel: TownWording.drinkActionSemantic,
              onPressed: onDrink,
            ),
          ),
          const SizedBox(width: 8),
        ],
        disc,
      ],
    );
  }
}

/// The quiet-mode button docked at the bottom start while quiet mode is on, so
/// the learner can always turn it off.
class RoomQuietDock extends StatelessWidget {
  const RoomQuietDock({super.key, required this.onToggle});

  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => RoomHudFocus(
    onActivate: onToggle,
    inset: 0,
    child: TownHudIconButton(
      buttonKey: TownRoomKeys.quietToggleKey,
      icon: NocheIcons.headphones,
      semanticLabel: TownWording.quietModeOnSemantic,
      active: true,
      toggled: true,
      onPressed: onToggle,
    ),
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
