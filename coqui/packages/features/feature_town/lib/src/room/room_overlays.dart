import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Minimal translucent floating top HUD over the full-bleed room scene.
class TownRoomHudOverlay extends StatelessWidget {
  const TownRoomHudOverlay({
    super.key,
    required this.snapshot,
    required this.isHome,
    required this.itemsDrawerOpen,
    required this.onToggleItemsDrawer,
    this.onOpenMap,
    this.actionableNeeds = const [],
    this.selectedNeed,
    this.onTapNeedBadge,
    this.showActiveQuietToggle = false,
    this.onToggleQuietMode,
    this.showQuestButton = false,
    this.questHasActive = false,
    this.onOpenQuests,
  });

  final TownSnapshot snapshot;
  final bool isHome;
  final bool itemsDrawerOpen;
  final VoidCallback onToggleItemsDrawer;
  final VoidCallback? onOpenMap;
  final List<({NeedArea area, NeedSeverity severity})> actionableNeeds;
  final NeedArea? selectedNeed;
  final ValueChanged<NeedArea>? onTapNeedBadge;
  final bool showActiveQuietToggle;
  final VoidCallback? onToggleQuietMode;
  final bool showQuestButton;
  final bool questHasActive;
  final VoidCallback? onOpenQuests;

  static String buildingLabel(TownBuilding b, TownPack pack) {
    final signKey = 'sign_${b.id}';
    final signText = pack.signs[signKey];
    if (signText != null && signText.isNotEmpty) return signText;
    final roomSignKey = pack.rooms[b.entryRoomId]?.signAnchors
        .map((a) => pack.signs[a.textKey])
        .firstWhere((s) => s != null && s.isNotEmpty, orElse: () => null);
    if (roomSignKey != null && roomSignKey.isNotEmpty) return roomSignKey;
    return TownWording.buildingFallbackLabel(b.id);
  }

  @override
  Widget build(BuildContext context) {
    final showItemsToggle = !isHome || snapshot.ownedHomeItems.isNotEmpty;
    final showQuietHudToggle =
        showActiveQuietToggle && onToggleQuietMode != null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (onOpenMap != null)
          TownHudIconButton(
            buttonKey: TownRoomKeys.mapButtonKey,
            icon: NocheIcons.map,
            semanticLabel: TownWording.townMapButton,
            onPressed: onOpenMap!,
          )
        else
          const SizedBox.shrink(),
        const SizedBox(width: 8),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < actionableNeeds.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    TownNeedBadge(
                      key: TownRoomKeys.needBadgeKey(actionableNeeds[i].area),
                      area: actionableNeeds[i].area,
                      severity: actionableNeeds[i].severity,
                      selected: selectedNeed == actionableNeeds[i].area,
                      semanticLabel: TownWording.needVisualSemantic(
                        actionableNeeds[i].area,
                      ),
                      onPressed: onTapNeedBadge != null
                          ? () => onTapNeedBadge!(actionableNeeds[i].area)
                          : null,
                    ),
                  ],
                  if (showQuietHudToggle) ...[
                    if (actionableNeeds.isNotEmpty) const SizedBox(width: 4),
                    TownHudIconButton(
                      buttonKey: TownRoomKeys.quietToggleKey,
                      icon: NocheIcons.headphones,
                      semanticLabel: TownWording.quietModeOnSemantic,
                      active: true,
                      toggled: true,
                      onPressed: onToggleQuietMode!,
                    ),
                  ],
                  if (showQuestButton && onOpenQuests != null) ...[
                    if (actionableNeeds.isNotEmpty || showQuietHudToggle)
                      const SizedBox(width: 4),
                    TownQuestButton(
                      hasActiveQuests: questHasActive,
                      onPressed: onOpenQuests!,
                    ),
                  ],
                  if (showItemsToggle) ...[
                    if (actionableNeeds.isNotEmpty ||
                        showQuietHudToggle ||
                        (showQuestButton && onOpenQuests != null))
                      const SizedBox(width: 4),
                    TownHudIconButton(
                      buttonKey: TownRoomKeys.itemsDrawerToggleKey,
                      icon: TownIcons.gear,
                      semanticLabel: isHome
                          ? TownWording.homeItemsButton
                          : TownWording.shopItemsButton,
                      active: itemsDrawerOpen,
                      onPressed: onToggleItemsDrawer,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact in-world doorway sign pill showing icon + localized destination name.
class TownDoorwaySign extends StatelessWidget {
  const TownDoorwaySign({
    super.key,
    required this.doorway,
    required this.pack,
    required this.dir,
    required this.locale,
    required this.onTap,
    this.isGuided = false,
  });

  final TownRoomDoorway doorway;
  final TownPack pack;
  final TextDirection dir;
  final Locale locale;
  final VoidCallback onTap;
  final bool isGuided;

  static String? _cleanSign(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final concise = trimmed.split(' — ').first.trim();
    return concise.isEmpty ? null : concise;
  }

  /// Resolves the concise destination label for [doorway] from [pack].
  static String resolveLabel(TownRoomDoorway doorway, TownPack pack) {
    if (doorway.labelKey != null) {
      final direct = _cleanSign(pack.signs[doorway.labelKey!]);
      if (direct != null) return direct;
    }
    if (doorway.targetKind == TownDoorwayTargetKind.room &&
        doorway.targetRoomId != null) {
      final targetRoom = pack.rooms[doorway.targetRoomId!];
      if (targetRoom != null) {
        for (final anchor in targetRoom.signAnchors) {
          final signText = _cleanSign(pack.signs[anchor.textKey]);
          if (signText != null) return signText;
        }
      }
      return TownWording.roomFallbackLabel(doorway.targetRoomId!);
    }
    if (doorway.targetKind == TownDoorwayTargetKind.townMap) {
      final signTownMap = _cleanSign(pack.signs['sign_town_map']);
      if (signTownMap != null) return signTownMap;
      final a11yMap = pack.language.a11yWords['map']?.trim();
      if (a11yMap != null && a11yMap.isNotEmpty) return a11yMap;
      final tabMap = pack.language.tabNames['map']?.trim();
      if (tabMap != null && tabMap.isNotEmpty) return tabMap;
      return TownWording.townMapButton;
    }
    return TownWording.townMapButton;
  }

  Widget _buildIcon(Color color) {
    if (doorway.targetKind == TownDoorwayTargetKind.townMap) {
      return NocheIcon(NocheIcons.map, size: 12, color: color);
    }
    final targetRoomId = doorway.targetRoomId ?? '';
    if (targetRoomId.contains('kitchen')) {
      return NocheIcon(TownIcons.hungry, size: 12, color: color);
    }
    if (targetRoomId.contains('bedroom')) {
      return NocheIcon(TownIcons.tired, size: 12, color: color);
    }
    return switch (doorway.direction) {
      TownDoorwayDirection.north => NocheIcon(
        NocheIcons.chevronUp,
        size: 12,
        color: color,
      ),
      TownDoorwayDirection.south || TownDoorwayDirection.exit => NocheIcon(
        NocheIcons.chevronDown,
        size: 12,
        color: color,
      ),
      TownDoorwayDirection.west => Directionality(
        textDirection: TextDirection.ltr,
        child: NocheIcon(NocheIcons.back, size: 12, color: color),
      ),
      TownDoorwayDirection.east => Directionality(
        textDirection: TextDirection.ltr,
        child: Transform.flip(
          flipX: true,
          child: NocheIcon(NocheIcons.back, size: 12, color: color),
        ),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final label = resolveLabel(doorway, pack);
    final borderColor = isGuided ? NocheColors.next : NocheColors.line;
    final fgColor = isGuided ? NocheColors.next : NocheColors.text;
    return Semantics(
      button: true,
      label: TownWording.returnDoorwaySemantic(label),
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: 6,
            vertical: 3,
          ),
          decoration: BoxDecoration(
            color: NocheColors.panel.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(NocheSize.chipRadius),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildIcon(fgColor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  textDirection: dir,
                  locale: locale,
                  style: NocheType.forScript(
                    NocheType.label,
                    pack.language.script,
                  ).copyWith(color: fgColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small, non-interactive room title plate shown briefly upon entering a room.
class TownRoomTitlePlate extends StatelessWidget {
  const TownRoomTitlePlate({
    super.key,
    required this.title,
    required this.script,
    required this.dir,
    required this.locale,
  });

  final String title;
  final String script;
  final TextDirection dir;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        key: TownRoomKeys.roomTitlePlateKey,
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 12,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: NocheColors.panel.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(NocheSize.chipRadius),
          border: Border.all(color: NocheColors.line, width: 1),
        ),
        child: Text(
          title,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textDirection: dir,
          locale: locale,
          style: NocheType.forScript(
            NocheType.labelStrong,
            script,
          ).copyWith(color: NocheColors.text),
        ),
      ),
    );
  }
}

/// Round translucent HUD button, shared with the subtitle bar.
class TownHudIconButton extends StatelessWidget {
  const TownHudIconButton({
    super.key,
    required this.buttonKey,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.active = false,
    this.toggled,
  });

  final Key buttonKey;
  final NocheIconData icon;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool active;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? NocheColors.chip.withValues(alpha: 0.94)
        : NocheColors.panel.withValues(alpha: 0.88);
    final borderColor = active ? NocheColors.next : NocheColors.line;
    final iconColor = active ? NocheColors.next : NocheColors.text;
    return Semantics(
      button: true,
      toggled: toggled,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onPressed,
      child: GestureDetector(
        key: buttonKey,
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: borderColor, width: 1),
          ),
          alignment: AlignmentDirectional.center,
          child: NocheIcon(icon, size: 18, color: iconColor),
        ),
      ),
    );
  }
}

/// Compact floating Noche camera controls for 3D rooms (corner orbit + 1×/2× zoom).
class Town3dCameraControls extends StatelessWidget {
  const Town3dCameraControls({
    super.key,
    required this.cameraZoom,
    required this.onOrbitCorner,
    required this.onToggleZoom,
  });

  final int cameraZoom;
  final VoidCallback onOrbitCorner;
  final VoidCallback onToggleZoom;

  @override
  Widget build(BuildContext context) {
    final isZoomed = cameraZoom > 1;
    final zoomBg = isZoomed
        ? NocheColors.chip.withValues(alpha: 0.94)
        : NocheColors.panel.withValues(alpha: 0.88);
    final zoomBorder = isZoomed ? NocheColors.next : NocheColors.line;
    final zoomFg = isZoomed ? NocheColors.next : NocheColors.text;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: TownWording.cameraOrbitSemantic,
          excludeSemantics: true,
          onTap: onOrbitCorner,
          child: GestureDetector(
            key: TownRoomKeys.cameraOrbitButtonKey,
            behavior: HitTestBehavior.opaque,
            onTap: onOrbitCorner,
            child: Container(
              height: 32,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: NocheColors.panel.withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                border: Border.all(color: NocheColors.line, width: 1),
              ),
              alignment: AlignmentDirectional.center,
              child: const NocheIcon(
                NocheIcons.replay,
                size: 16,
                color: NocheColors.text,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Semantics(
          button: true,
          toggled: isZoomed,
          label: isZoomed
              ? TownWording.cameraZoomOutSemantic
              : TownWording.cameraZoomInSemantic,
          excludeSemantics: true,
          onTap: onToggleZoom,
          child: GestureDetector(
            key: TownRoomKeys.cameraZoomButtonKey,
            behavior: HitTestBehavior.opaque,
            onTap: onToggleZoom,
            child: Container(
              height: 32,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: zoomBg,
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                border: Border.all(color: zoomBorder, width: 1),
              ),
              alignment: AlignmentDirectional.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NocheIcon(NocheIcons.search, size: 14, color: zoomFg),
                  const SizedBox(width: 4),
                  Text(
                    TownWording.cameraZoomLabel(cameraZoom),
                    style: NocheType.labelStrong.copyWith(color: zoomFg),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The one open quest, always on screen in a scripted room: its sentence and
/// how many of its steps are met. A tap opens the quest sheet.
class TownActiveQuestPill extends StatelessWidget {
  const TownActiveQuestPill({
    super.key,
    required this.card,
    required this.pack,
    required this.onPressed,
  });

  /// A card [primaryOf] chose.
  final QuestCard card;
  final TownPack pack;
  final VoidCallback onPressed;

  /// The first open quest that is no prank, else the first open one. A quest
  /// without a sentence in [pack] cannot be shown, so it is passed over.
  static QuestCard? primaryOf(List<QuestCard> cards, TownPack pack) {
    final open = [
      for (final c in cards)
        if (!c.isDone && (pack.signs[c.labelKey]?.trim() ?? '').isNotEmpty) c,
    ];
    for (final c in open) {
      if (!c.isCheeky) return c;
    }
    return open.isEmpty ? null : open.first;
  }

  @override
  Widget build(BuildContext context) {
    final label = TownWording.questPillLabel(
      pack.signs[card.labelKey]!.trim(),
      card.stepsDone,
      card.stepsTotal,
    );
    return Semantics(
      button: true,
      label: TownWording.questPillSemantic(label),
      excludeSemantics: true,
      onTap: onPressed,
      child: GestureDetector(
        key: TownRoomKeys.activeQuestPillKey,
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: _TownQuestPlate(
          icon: NocheIcons.clipboard,
          color: NocheColors.next,
          label: label,
          pack: pack,
        ),
      ),
    );
  }
}

/// A short, non-interactive "quest done" plate: a check and the sentence.
class TownQuestDoneToast extends StatelessWidget {
  const TownQuestDoneToast({
    super.key,
    required this.sentence,
    required this.pack,
    required this.reduceMotion,
  });

  final String sentence;
  final TownPack pack;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Semantics(
      liveRegion: true,
      label: TownWording.questCardDoneSemantic(sentence),
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        key: TownRoomKeys.questDoneToastKey,
        tween: Tween<double>(begin: reduceMotion ? 1.0 : 0.0, end: 1.0),
        duration: reduceMotion ? Duration.zero : TownMotion.questToastFade,
        builder: (context, opacity, child) =>
            Opacity(opacity: opacity, child: child),
        child: _TownQuestPlate(
          icon: NocheIcons.check,
          color: NocheColors.right,
          label: sentence,
          pack: pack,
        ),
      ),
    ),
  );
}

class _TownQuestPlate extends StatelessWidget {
  const _TownQuestPlate({
    required this.icon,
    required this.color,
    required this.label,
    required this.pack,
  });

  final NocheIconData icon;
  final Color color;
  final String label;
  final TownPack pack;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 44),
    padding: const EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: NocheColors.panel.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(NocheSize.chipRadius),
      border: Border.all(color: color, width: 1),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NocheIcon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textDirection: pack.language.direction.textDirection,
            locale: Locale(pack.language.code),
            style: NocheType.forScript(
              NocheType.label,
              pack.language.script,
            ).copyWith(color: NocheColors.text),
          ),
        ),
      ],
    ),
  );
}

/// What the kid can do with the thing in their hand: drink it when it can be
/// drunk, and always put it down.
class TownHeldActionPills extends StatelessWidget {
  const TownHeldActionPills({
    super.key,
    required this.pack,
    required this.canDrink,
    required this.onDrink,
    required this.onPutDown,
  });

  final TownPack pack;
  final bool canDrink;
  final VoidCallback onDrink;
  final VoidCallback onPutDown;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.end,
    spacing: 8,
    runSpacing: 8,
    children: [
      if (canDrink)
        NochePill.outline(
          key: TownRoomKeys.heldDrinkActionKey,
          label: pack.signs['town_held_drink'] ?? TownWording.drinkActionButton,
          semanticLabel: TownWording.drinkActionSemantic,
          onPressed: onDrink,
        ),
      NochePill.outline(
        key: TownRoomKeys.heldPutDownActionKey,
        label:
            pack.signs['town_held_put_down'] ?? TownWording.putDownActionButton,
        semanticLabel: TownWording.putDownActionSemantic,
        onPressed: onPutDown,
      ),
    ],
  );
}
