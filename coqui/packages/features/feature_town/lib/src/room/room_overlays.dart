import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/room/room_hud_focus.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The top row of the room HUD: the Map button at the start, and at the end
/// either [goalRing] (a scripted room) or the needs and the items gear.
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
    this.goalRing,
    this.scripted = false,
  });

  /// The most need badges the row shows.
  static const int maxNeedBadges = 2;

  final TownSnapshot snapshot;
  final bool isHome;
  final bool itemsDrawerOpen;
  final VoidCallback onToggleItemsDrawer;
  final VoidCallback? onOpenMap;
  final List<({NeedArea area, NeedSeverity severity})> actionableNeeds;
  final NeedArea? selectedNeed;
  final ValueChanged<NeedArea>? onTapNeedBadge;

  /// The goal ring button of a scripted room, or null when nothing is open.
  final Widget? goalRing;

  /// Whether the room is scripted: it then shows only [goalRing] at the end.
  final bool scripted;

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
    // The gear has a job in a shop, and at home once something is owned.
    final showItemsToggle = !isHome || snapshot.ownedHomeItems.isNotEmpty;
    final needs = actionableNeeds.take(maxNeedBadges).toList();
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (onOpenMap != null)
          RoomHudFocus(
            onActivate: onOpenMap,
            child: TownRoomRoundButton(
              key: TownRoomKeys.mapButtonKey,
              icon: NocheIcons.map,
              semanticLabel: TownWording.townMapButton,
              onPressed: onOpenMap,
            ),
          )
        else
          const SizedBox(height: NocheSize.touch),
        const SizedBox(width: 8),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: scripted
                ? (goalRing ?? const SizedBox.shrink())
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < needs.length; i++) ...[
                          if (i > 0) const SizedBox(width: 4),
                          TownNeedBadge.forKind(
                            key: TownRoomKeys.needBadgeKey(needs[i].area),
                            kind: needs[i].area.uiNeedKind,
                            level: needs[i].severity.uiNeedLevel,
                            selected: selectedNeed == needs[i].area,
                            semanticLabel: TownWording.needVisualSemantic(
                              needs[i].area,
                            ),
                            onPressed: onTapNeedBadge != null
                                ? () => onTapNeedBadge!(needs[i].area)
                                : null,
                          ),
                        ],
                        if (showItemsToggle) ...[
                          if (needs.isNotEmpty) const SizedBox(width: 4),
                          TownRoomRoundButton(
                            key: TownRoomKeys.itemsDrawerToggleKey,
                            icon: TownIcons.gear,
                            semanticLabel: isHome
                                ? TownWording.homeItemsButton
                                : TownWording.shopItemsButton,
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
