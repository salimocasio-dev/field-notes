import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/room/house_door_icons.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/town_a1_layer.dart';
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
    required this.goalRing,
    this.handBadge,
  });

  final TownSnapshot snapshot;
  final bool isHome;
  final bool itemsDrawerOpen;
  final List<({NeedArea area, NeedSeverity severity})> actionableNeeds;
  final NeedArea? selectedNeed;

  /// The goal ring button of a scripted room; null while no quest is open.
  /// In a room without a script it is not used.
  final Widget? goalRing;

  /// Held-item badge (44 px disc + optional Drink pill) shown at top-end.
  final Widget? handBadge;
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

  static RoomHudCues resolve({
    required bool hasArrivalPlan,
    required bool kidMode,
    required String? activeCompanionId,
    required bool hasActivePrompt,
    bool hasActiveScript = false,
    required TownPack pack,
    required TownSnapshot snapshot,
    required ProgressStore progress,
    required int nowMs,
    required Set<String> localRecheckIds,
    required VoidCallback? onRequestGrowUp,
  }) {
    final hasRecheckDue =
        kidMode &&
        TownA1Layer.nextSessionRecheckItem(
              pack: pack,
              progress: progress,
              localRecheckIds: localRecheckIds,
              snapshot: snapshot,
              currentRoomId: snapshot.currentRoomId,
            ) !=
            null;
    final hasDueReview =
        kidMode &&
        TownA1Layer.nextDueReview(
              pack: pack,
              progress: progress,
              nowMs: nowMs,
              learnerLevel: snapshot.learnerLevel,
              snapshot: snapshot,
              currentRoomId: snapshot.currentRoomId,
            ) !=
            null;
    final gradReady =
        kidMode &&
        progress.a1Done &&
        TownA1Layer.isA1GraduationReady(pack: pack, progress: progress);
    return RoomHudCues(
      hasArrivalPlan: hasArrivalPlan,
      showDueCue:
          kidMode &&
          !hasActiveScript &&
          TownA1Layer.findCompanionNpc(pack) == null &&
          activeCompanionId == null &&
          !hasActivePrompt &&
          (hasDueReview || hasRecheckDue),
      showGrowUpCue:
          kidMode && !hasActivePrompt && gradReady && onRequestGrowUp != null,
    );
  }
}

/// The sentences the top of the screen shows.
@immutable
class RoomHudText {
  const RoomHudText({
    required this.pack,
    required this.dir,
    required this.locale,
    required this.roomTitleText,
    required this.roomTitleVisible,
    required this.roomTitleMounted,
    this.roomId,
    this.showFloorPlanToggle = false,
    this.floorPlanOpen = false,
  });

  final TownPack pack;
  final TextDirection dir;
  final Locale locale;
  final String? roomTitleText;
  final bool roomTitleVisible;
  final bool roomTitleMounted;
  final String? roomId;
  final bool showFloorPlanToggle;
  final bool floorPlanOpen;
}

/// What the top of the screen can be asked to do.
@immutable
class RoomHudActions {
  const RoomHudActions({
    required this.onTapNeedBadge,
    required this.onToggleItemsDrawer,
    required this.onOpenMap,
    required this.onStartDueReview,
    required this.onGrowUp,
    required this.onRoomTitleFadeEnd,
    this.onToggleFloorPlan,
  });

  final ValueChanged<NeedArea> onTapNeedBadge;
  final VoidCallback onToggleItemsDrawer;
  final VoidCallback? onOpenMap;
  final VoidCallback onStartDueReview;
  final VoidCallback? onGrowUp;
  final VoidCallback onRoomTitleFadeEnd;
  final VoidCallback? onToggleFloorPlan;
}

/// The floating top of the room screen: the button row, banners and title.
class RoomHudLayer extends StatelessWidget {
  static double topClearY(double padTop, {required bool house}) =>
      padTop + 8 + NocheSize.touch + 6;

  static Widget micNotice(
    double top,
    double viewportWidth,
    double? columnWidth,
  ) => PositionedDirectional(
    top: top + 68,
    start: columnWidth == null
        ? 16.0
        : math.max(16.0, (viewportWidth - columnWidth) / 2),
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: NocheColors.panel,
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            TownWording.micUnavailable,
            style: NocheType.labelStrong.copyWith(color: NocheColors.text),
          ),
        ),
      ),
    ),
  );

  const RoomHudLayer({
    super.key,
    required this.padTop,
    required this.reduceMotion,
    required this.scripted,
    required this.desktop,
    required this.status,
    required this.cues,
    required this.text,
    required this.actions,
  });

  /// The widest the HUD column gets on a desktop screen.
  static const double desktopColumnWidth = 720;

  final double padTop;
  final bool reduceMotion;

  /// Whether the room has a script: its top end is the goal ring only.
  final bool scripted;

  /// Whether the screen is wide: the HUD then sits in a centred column.
  final bool desktop;
  final RoomHudStatus status;
  final RoomHudCues cues;
  final RoomHudText text;
  final RoomHudActions actions;

  @override
  Widget build(BuildContext context) {
    final RoomHudText(:pack, :dir, :locale, :roomTitleText) = text;
    final RoomHudCues(:hasArrivalPlan, :showDueCue, :showGrowUpCue) = cues;
    final hasTitle =
        text.roomTitleMounted &&
        roomTitleText != null &&
        roomTitleText.isNotEmpty;
    final Widget? roomTagWidget = !hasTitle
        ? null
        : text.showFloorPlanToggle
        ? IgnorePointer(
            ignoring: text.floorPlanOpen,
            child: ExcludeSemantics(
              excluding: text.floorPlanOpen,
              child: AnimatedOpacity(
                opacity: text.floorPlanOpen ? 0.0 : 1.0,
                duration: reduceMotion ? Duration.zero : NocheMotion.quick,
                child: TownRoomTitlePlate(
                  title: roomTitleText,
                  script: pack.language.script,
                  dir: dir,
                  locale: locale,
                  state: text.roomTitleVisible
                      ? NocheTagState.named
                      : NocheTagState.rest,
                  icon: text.roomId != null
                      ? HouseDoorIcons.forRoomId(text.roomId!)
                      : null,
                  onTap: actions.onToggleFloorPlan,
                  showFloorPlanToggle: true,
                ),
              ),
            ),
          )
        : IgnorePointer(
            ignoring: true,
            child: ExcludeSemantics(
              excluding: text.floorPlanOpen || !text.roomTitleVisible,
              child: AnimatedOpacity(
                opacity: (!text.floorPlanOpen && text.roomTitleVisible)
                    ? 1.0
                    : 0.0,
                duration: reduceMotion
                    ? Duration.zero
                    : TownMotion.roomTitleFade,
                onEnd: actions.onRoomTitleFadeEnd,
                child: TownRoomTitlePlate(
                  title: roomTitleText,
                  script: pack.language.script,
                  dir: dir,
                  locale: locale,
                  state: NocheTagState.named,
                  onTap: null,
                  showFloorPlanToggle: false,
                ),
              ),
            ),
          );

    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: NocheSize.touch,
          child: TownRoomHudOverlay(
            snapshot: status.snapshot,
            isHome: status.isHome,
            itemsDrawerOpen: status.itemsDrawerOpen,
            actionableNeeds: status.actionableNeeds,
            selectedNeed: status.selectedNeed,
            onTapNeedBadge: actions.onTapNeedBadge,
            onToggleItemsDrawer: actions.onToggleItemsDrawer,
            onOpenMap: actions.onOpenMap,
            goalRing: status.goalRing,
            roomTag: roomTagWidget,
            scripted: scripted,
          ),
        ),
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
        if (status.handBadge != null) ...[
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.topEnd,
            child: status.handBadge!,
          ),
        ],
      ],
    );
    return PositionedDirectional(
      start: 12,
      end: 12,
      top: padTop + 8,
      child: desktop
          ? Align(
              alignment: AlignmentDirectional.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: desktopColumnWidth),
                child: column,
              ),
            )
          : column,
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
