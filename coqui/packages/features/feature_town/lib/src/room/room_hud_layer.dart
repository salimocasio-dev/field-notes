import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// What the HUD's icon row shows.
@immutable
class RoomHudStatus {
  const RoomHudStatus({
    required this.snapshot,
    required this.isHome,
    required this.itemsDrawerOpen,
    required this.actionableNeeds,
    required this.selectedNeed,
    required this.showActiveQuietToggle,
  });

  final TownSnapshot snapshot;
  final bool isHome;
  final bool itemsDrawerOpen;
  final List<({NeedArea area, NeedSeverity severity})> actionableNeeds;
  final NeedArea? selectedNeed;
  final bool showActiveQuietToggle;
}

/// The banner and the buttons under the icon row.
@immutable
class RoomHudCues {
  const RoomHudCues({
    required this.hasArrivalPlan,
    required this.showDueCue,
    required this.showGrowUpCue,
  });

  final bool hasArrivalPlan;
  final bool showDueCue;
  final bool showGrowUpCue;

  /// How far below the top inset the 3D camera buttons sit to clear the cues.
  double get cameraControlsTop => showDueCue && showGrowUpCue
      ? 156
      : (hasArrivalPlan || showDueCue || showGrowUpCue ? 112 : 60);
}

/// The sentences the top of the screen shows.
@immutable
class RoomHudText {
  const RoomHudText({
    required this.pack,
    required this.dir,
    required this.locale,
    required this.questCard,
    required this.questToastText,
    required this.roomTitleText,
    required this.roomTitleVisible,
    required this.roomTitleMounted,
  });

  final TownPack pack;
  final TextDirection dir;
  final Locale locale;
  final QuestCard? questCard;
  final String? questToastText;
  final String? roomTitleText;
  final bool roomTitleVisible;
  final bool roomTitleMounted;
}

/// What the top of the screen can be asked to do.
@immutable
class RoomHudActions {
  const RoomHudActions({
    required this.onTapNeedBadge,
    required this.onToggleQuietMode,
    required this.onToggleItemsDrawer,
    required this.onOpenMap,
    required this.onOpenQuestSheet,
    required this.onStartDueReview,
    required this.onGrowUp,
    required this.onRoomTitleFadeEnd,
  });

  final ValueChanged<NeedArea> onTapNeedBadge;
  final VoidCallback onToggleQuietMode;
  final VoidCallback onToggleItemsDrawer;
  final VoidCallback? onOpenMap;
  final VoidCallback onOpenQuestSheet;
  final VoidCallback onStartDueReview;
  final VoidCallback? onGrowUp;
  final VoidCallback onRoomTitleFadeEnd;
}

/// The floating top of the room screen: icon row, quest, banners and title.
class RoomHudLayer extends StatelessWidget {
  const RoomHudLayer({
    super.key,
    required this.padTop,
    required this.reduceMotion,
    required this.status,
    required this.cues,
    required this.text,
    required this.actions,
  });

  final double padTop;
  final bool reduceMotion;
  final RoomHudStatus status;
  final RoomHudCues cues;
  final RoomHudText text;
  final RoomHudActions actions;

  @override
  Widget build(BuildContext context) {
    final RoomHudText(
      :pack,
      :dir,
      :locale,
      :questCard,
      :questToastText,
      :roomTitleText,
    ) = text;
    final RoomHudCues(:hasArrivalPlan, :showDueCue, :showGrowUpCue) = cues;

    return PositionedDirectional(
      start: 12,
      end: 12,
      top: padTop + 8,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TownRoomHudOverlay(
            snapshot: status.snapshot,
            isHome: status.isHome,
            itemsDrawerOpen: status.itemsDrawerOpen,
            actionableNeeds: status.actionableNeeds,
            selectedNeed: status.selectedNeed,
            onTapNeedBadge: actions.onTapNeedBadge,
            showActiveQuietToggle: status.showActiveQuietToggle,
            onToggleQuietMode: actions.onToggleQuietMode,
            onToggleItemsDrawer: actions.onToggleItemsDrawer,
            onOpenMap: actions.onOpenMap,
          ),
          if (questCard != null) ...[
            const SizedBox(height: 6),
            // Clear of the camera buttons at the end side.
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 52),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TownActiveQuestPill(
                  card: questCard,
                  pack: pack,
                  onPressed: actions.onOpenQuestSheet,
                ),
              ),
            ),
          ],
          if (questToastText != null) ...[
            const SizedBox(height: 6),
            Center(
              child: TownQuestDoneToast(
                sentence: questToastText,
                pack: pack,
                reduceMotion: reduceMotion,
              ),
            ),
          ],
          if (hasArrivalPlan || showDueCue || showGrowUpCue) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: hasArrivalPlan
                  ? MainAxisAlignment.spaceBetween
                  : MainAxisAlignment.end,
              children: [
                if (hasArrivalPlan) Flexible(child: _planBanner()),
                if (hasArrivalPlan && (showDueCue || showGrowUpCue))
                  const SizedBox(width: 8),
                if (showDueCue || showGrowUpCue) Flexible(child: _cueButtons()),
              ],
            ),
          ],
          if (text.roomTitleMounted &&
              roomTitleText != null &&
              roomTitleText.isNotEmpty) ...[
            const SizedBox(height: 6),
            Center(
              child: AnimatedOpacity(
                opacity: text.roomTitleVisible ? 1.0 : 0.0,
                duration: reduceMotion
                    ? Duration.zero
                    : TownMotion.roomTitleFade,
                onEnd: actions.onRoomTitleFadeEnd,
                child: TownRoomTitlePlate(
                  title: roomTitleText,
                  script: pack.language.script,
                  dir: dir,
                  locale: locale,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Says that a planned visit is why someone is here.
  Widget _planBanner() => Align(
    alignment: AlignmentDirectional.centerStart,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        key: TownRoomKeys.planEncounterBannerKey,
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 10,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: NocheColors.panel.withValues(alpha: 0.90),
          borderRadius: BorderRadius.circular(NocheSize.chipRadius),
          border: Border.all(color: NocheColors.next, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            NocheIcon(NocheIcons.clock, size: 14, color: NocheColors.next),
            const SizedBox(width: 6),
            Text(
              TownWording.planEncounterLabel,
              maxLines: 1,
              softWrap: false,
              style: NocheType.labelStrong.copyWith(color: NocheColors.next),
            ),
          ],
        ),
      ),
    ),
  );

  /// The due review and grow up buttons.
  Widget _cueButtons() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      if (cues.showDueCue)
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerEnd,
          child: NochePill.outline(
            key: TownRoomKeys.a1DueReviewButtonKey,
            label: TownWording.a1DueReviewButton,
            semanticLabel: TownWording.a1DueReviewSemantic(),
            onPressed: actions.onStartDueReview,
          ),
        ),
      if (cues.showDueCue && cues.showGrowUpCue) const SizedBox(height: 8),
      if (cues.showGrowUpCue)
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerEnd,
          child: NochePill.selected(
            key: TownRoomKeys.a1GrowUpButtonKey,
            label: TownWording.a1GrowUpButton,
            semanticLabel: TownWording.a1GrowUpSemantic(),
            onPressed: actions.onGrowUp,
          ),
        ),
    ],
  );
}

/// The 3D room's corner and zoom buttons, under the HUD at the end side.
class RoomCameraControlsLayer extends StatelessWidget {
  const RoomCameraControlsLayer({
    super.key,
    required this.top,
    required this.cameraZoom,
    required this.onOrbitCorner,
    required this.onToggleZoom,
  });

  final double top;
  final int cameraZoom;
  final VoidCallback onOrbitCorner;
  final VoidCallback onToggleZoom;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    end: 12,
    top: top,
    child: Town3dCameraControls(
      cameraZoom: cameraZoom,
      onOrbitCorner: onOrbitCorner,
      onToggleZoom: onToggleZoom,
    ),
  );
}
