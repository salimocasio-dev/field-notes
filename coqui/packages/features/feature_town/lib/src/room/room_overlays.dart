import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/room/house_door_icons.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

enum _HudSlot { start, center, end }

class _HudRowDelegate extends MultiChildLayoutDelegate {
  _HudRowDelegate({required this.textDirection});

  final TextDirection textDirection;

  @override
  void performLayout(Size size) {
    final totalW = size.width;
    final totalH = size.height;
    final startSize = hasChild(_HudSlot.start)
        ? layoutChild(_HudSlot.start, BoxConstraints.loose(size))
        : Size.zero;
    final startW = startSize.width;
    final maxEndW = math.max(0.0, totalW - (startW > 0 ? startW + 8.0 : 0.0));
    final endSize = hasChild(_HudSlot.end)
        ? layoutChild(
            _HudSlot.end,
            BoxConstraints(maxWidth: maxEndW, maxHeight: totalH),
          )
        : Size.zero;
    final endW = endSize.width;

    if (hasChild(_HudSlot.start)) {
      final startX = textDirection == TextDirection.ltr ? 0.0 : totalW - startW;
      positionChild(
        _HudSlot.start,
        Offset(startX, (totalH - startSize.height) * 0.5),
      );
    }
    if (hasChild(_HudSlot.end)) {
      final endX = textDirection == TextDirection.ltr ? totalW - endW : 0.0;
      positionChild(
        _HudSlot.end,
        Offset(endX, (totalH - endSize.height) * 0.5),
      );
    }
    if (hasChild(_HudSlot.center)) {
      final freeStart = startW + 8.0;
      final freeEnd = totalW - endW - 8.0;
      final freeSpan = math.max(0.0, freeEnd - freeStart);
      final centerSize = layoutChild(
        _HudSlot.center,
        BoxConstraints(maxWidth: freeSpan, maxHeight: NocheSize.touch),
      );
      final tagW = centerSize.width;
      final centeredStart = (totalW - tagW) * 0.5;
      final logicalStart =
          (centeredStart >= freeStart && centeredStart + tagW <= freeEnd)
          ? centeredStart
          : freeStart + math.max(0.0, (freeSpan - tagW) * 0.5);
      final physX = textDirection == TextDirection.ltr
          ? logicalStart
          : totalW - logicalStart - tagW;
      positionChild(
        _HudSlot.center,
        Offset(physX, (totalH - centerSize.height) * 0.5),
      );
    }
  }

  @override
  bool shouldRelayout(_HudRowDelegate oldDelegate) =>
      textDirection != oldDelegate.textDirection;
}

/// The top row of the room HUD: the Map button at the start, optional [roomTag]
/// centred in the row, and at the end either [goalRing] (a scripted room) or
/// the needs and the items gear.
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
    this.roomTag,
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

  /// Optional room name / switcher tag centred in the HUD row.
  final Widget? roomTag;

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
    final endChild = scripted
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
                if (goalRing != null) ...[
                  if (needs.isNotEmpty || showItemsToggle)
                    const SizedBox(width: 4),
                  goalRing!,
                ],
              ],
            ),
          );

    return CustomMultiChildLayout(
      delegate: _HudRowDelegate(textDirection: Directionality.of(context)),
      children: [
        LayoutId(
          id: _HudSlot.start,
          child: onOpenMap != null
              ? TownRoomRoundButton(
                  key: TownRoomKeys.mapButtonKey,
                  icon: NocheIcons.map,
                  semanticLabel: TownWording.townMapButton,
                  onPressed: onOpenMap,
                )
              : const SizedBox(height: NocheSize.touch),
        ),
        if (roomTag != null) LayoutId(id: _HudSlot.center, child: roomTag!),
        LayoutId(id: _HudSlot.end, child: endChild),
      ],
    );
  }
}

/// Thin wrapper over [NocheTag] for in-world doorway signs.
class TownDoorwaySign extends StatelessWidget {
  const TownDoorwaySign({
    super.key,
    required this.doorway,
    required this.pack,
    required this.dir,
    required this.locale,
    required this.onTap,
    this.state = NocheTagState.rest,
    this.growToward = NocheTagGrow.end,
    this.isHousePlate = false,
  });

  final TownRoomDoorway doorway;
  final TownPack pack;
  final TextDirection dir;
  final Locale locale;
  final VoidCallback? onTap;
  final NocheTagState state;
  final NocheTagGrow growToward;
  final bool isHousePlate;

  static const NocheIconData _eastChevron = NocheIconData(
    [NocheIconShape('M9 6L15 12L9 18')],
    strokeWidth: 2.5,
    matchTextDirection: true,
  );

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

  /// Resolves the 16 px icon glyph for [doorway].
  static NocheIconData resolveIcon(
    TownRoomDoorway doorway, {
    bool isHousePlate = false,
  }) {
    if (isHousePlate) {
      return HouseDoorIcons.forDoorwayId(
        doorway.id,
        targetRoomId: doorway.targetRoomId,
      );
    }
    if (doorway.targetKind == TownDoorwayTargetKind.townMap) {
      return NocheIcons.map;
    }
    final targetRoomId = doorway.targetRoomId ?? '';
    if (targetRoomId.contains('kitchen')) {
      return TownIcons.hungry;
    }
    if (targetRoomId.contains('bedroom')) {
      return TownIcons.tired;
    }
    return switch (doorway.direction) {
      TownDoorwayDirection.north => NocheIcons.chevronUp,
      TownDoorwayDirection.south ||
      TownDoorwayDirection.exit => NocheIcons.chevronDown,
      TownDoorwayDirection.west => NocheIcons.back,
      TownDoorwayDirection.east => _eastChevron,
    };
  }

  @override
  Widget build(BuildContext context) {
    final label = resolveLabel(doorway, pack);
    if (state == NocheTagState.locked) {
      return NocheTag(
        state: NocheTagState.locked,
        icon: NocheIcons.lock,
        name: null,
        script: pack.language.script,
        locale: locale,
        textDirection: dir,
        growToward: growToward,
        onPressed: null,
        semanticLabel: TownWording.lockedPlaceSemantic(label),
      );
    }
    return NocheTag(
      state: state,
      icon: resolveIcon(doorway, isHousePlate: isHousePlate),
      name: label,
      script: pack.language.script,
      locale: locale,
      textDirection: dir,
      growToward: growToward,
      onPressed: onTap,
      semanticLabel: TownWording.returnDoorwaySemantic(label),
    );
  }
}

/// Room title tag shown in the HUD row upon entering a room (tappable
/// switcher trigger inside `family_house_*` rooms).
class TownRoomTitlePlate extends StatelessWidget {
  const TownRoomTitlePlate({
    super.key,
    required this.title,
    required this.script,
    required this.dir,
    required this.locale,
    this.state = NocheTagState.named,
    this.icon,
    this.onTap,
    this.showFloorPlanToggle = false,
  });

  final String title;
  final String script;
  final TextDirection dir;
  final Locale locale;
  final NocheTagState state;
  final NocheIconData? icon;
  final VoidCallback? onTap;
  final bool showFloorPlanToggle;

  @override
  Widget build(BuildContext context) {
    return NocheTag(
      key: TownRoomKeys.roomTitlePlateKey,
      state: state,
      icon: icon,
      name: title,
      script: script,
      locale: locale,
      textDirection: dir,
      growToward: NocheTagGrow.center,
      onPressed: onTap,
      semanticLabel: showFloorPlanToggle || onTap != null
          ? TownWording.housePlanToggleSemantic(title)
          : title,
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
    return Pressable(
      key: buttonKey,
      onPressed: onPressed,
      disc: true,
      rimInset: 0,
      semanticLabel: semanticLabel,
      selected: toggled,
      builder: (context, _) => Container(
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
    );
  }
}
