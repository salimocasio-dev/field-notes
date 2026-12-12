import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/room/room_actors_host.dart';
import 'package:feature_town/src/room/room_script_bridge.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The pop-up picker for the small things on a table: when it opens, what
/// its tiles are, and what each tap does.
///
/// A tap on the surface, or on a thing resting on it, opens the tray when two
/// or more things rest there, or when the kid holds something and at least one
/// does. Otherwise the tap acts at once, as a tap on any prop does. Every
/// action, and every tap outside the tray, closes it.
final class RoomSurfaceTray {
  RoomSurfaceTray(this.host, this.session, this.bridge);

  final RoomScreenHost host;
  final RoomSession session;
  final RoomScriptBridge bridge;

  /// The surface prop the tray is open for, if one is.
  String? openSurfaceId;

  RoomScript? get _script => session.activeScript;

  /// The surface that a tap on [propId] belongs to: the surface itself or a
  /// thing that rests on it.
  String? surfaceOf(String propId) {
    final script = _script;
    if (script == null) return null;
    for (final e in script.surfaceProps.entries) {
      if (e.key == propId || e.value.contains(propId)) return e.key;
    }
    return null;
  }

  /// The things now resting on [surfaceId], in tray order.
  List<String> restingOn(String surfaceId) {
    final script = _script;
    if (script == null) return const [];
    final states = script.propStates;
    return [
      for (final id in script.surfaceProps[surfaceId] ?? const <String>[])
        if (!const {
              'held',
              'cleared',
              'hidden',
              'eaten',
              'off',
            }.contains(states[id]) &&
            touchAreaOf(id) != null)
          id,
    ];
  }

  /// The touch area that stands for the script prop [propId].
  String? touchAreaOf(String propId) {
    final script = _script;
    if (script == null) return null;
    for (final e in script.targets.entries) {
      if (e.value.id == propId) return e.key;
    }
    return null;
  }

  /// Opens the tray when [tap] should and says where the kid walks; null when
  /// the tap acts at once.
  RoomTrayOpening? openFor(RoomTapBound tap) {
    final script = _script;
    if (script == null || tap.target.kind != RoomTargetKind.prop) return null;
    final surfaceId = surfaceOf(tap.target.id);
    if (surfaceId == null) return null;
    // Items on a seat have independent hit targets. A chair is not a
    // tabletop and its occupants should never swallow a direct pickup.
    final touchId = touchAreaOf(surfaceId);
    if (touchId == null ||
        script.targets[touchId]?.kind == RoomTargetKind.chair) {
      return null;
    }
    final resting = restingOn(surfaceId).length;
    final holding = script.heldItem != null;
    if (resting < 2 && !(holding && resting >= 1)) return null;
    host.update(() => openSurfaceId = surfaceId);
    return (
      touchAreaId: touchId,
      standSpotId: script.targets[touchId]?.standSpotId,
    );
  }

  void close() {
    if (openSurfaceId == null) return;
    host.update(() => openSurfaceId = null);
  }

  /// Closes the tray, then runs a tap on [propId] on the script.
  void _act(String propId) {
    openSurfaceId = null;
    bridge.actInRoom((h) => h.tapProp(propId), sparkle: true);
  }

  /// The tray's tiles for the thing the kid holds, or null when the tray is
  /// not open (or its surface is gone).
  List<TownSurfaceTrayItem>? tiles({
    required TownPack pack,
    required TownRoomVisualBundle bundle,
  }) {
    final script = _script;
    final surfaceId = openSurfaceId;
    if (script == null || surfaceId == null) return null;
    if (!script.surfaceProps.containsKey(surfaceId)) return null;
    final held = script.heldItem;
    final pouring =
        held != null && held.liquidId != null && (held.poursLeft ?? 0) > 0;
    final states = script.propStates;
    return [
      if (script.highlightTargetId == surfaceId ||
          script.highlightTargetId == touchAreaOf(surfaceId))
        _tile(
          surfaceId,
          pack: pack,
          bundle: bundle,
          state: states[surfaceId] ?? '',
          highlighted: true,
        ),
      for (final propId in restingOn(surfaceId))
        _tile(
          propId,
          pack: pack,
          bundle: bundle,
          state: states[propId] ?? '',
          highlighted: held == null
              ? script.highlightTargetId == propId ||
                    script.highlightTargetId == touchAreaOf(propId)
              : pouring && states[propId] == 'empty',
        ),
    ];
  }

  TownSurfaceTrayItem _tile(
    String propId, {
    required TownPack pack,
    required TownRoomVisualBundle bundle,
    required String state,
    required bool highlighted,
  }) {
    String? itemId;
    final touchId = touchAreaOf(propId);
    for (final a in bundle.layout.touchAreas) {
      if (a.id == touchId) itemId = a.itemId;
    }
    final scene = bundle.scene3d;
    if (itemId == null && scene != null) {
      final bake = scene.bakeFor(
        host.snapshot?.timeBlock ?? TownTimeBlock.morning,
        host.activeRoomCorner,
      );
      for (final target in scene.resolveHitTargets(
        bake,
        propStates: _script!.propStates,
      )) {
        if (target.touchAreaId == touchId) itemId = target.itemId;
      }
    }
    final item = itemId == null ? null : pack.items[itemId];
    final sprite = itemId == null ? null : bundle.itemSprites[itemId];
    final pours = state.startsWith('pours:')
        ? int.tryParse(state.substring('pours:'.length))
        : null;
    return TownSurfaceTrayItem(
      id: propId,
      semanticLabel: item?.lemma ?? propId,
      highlighted: highlighted,
      icon: sprite == null
          ? Icon(
              highlighted ? Icons.touch_app : Icons.category,
              color: NocheColors.text,
            )
          : SizedBox.square(
              dimension: 40,
              child: PixelView(
                pixels: sprite.px,
                width: sprite.w,
                height: sprite.h,
              ),
            ),
      badge: pours == null
          ? null
          : Container(
              width: 22,
              height: 22,
              alignment: AlignmentDirectional.center,
              decoration: BoxDecoration(
                color: NocheColors.chip,
                shape: BoxShape.circle,
                border: Border.all(color: NocheColors.bar),
              ),
              child: Text(
                '$pours',
                style: NocheType.labelStrong.copyWith(color: NocheColors.text),
              ),
            ),
    );
  }

  /// The tray as a layer over the whole room, or null when it is not open.
  Widget? layer({
    required TownPack pack,
    required TownRoomVisualBundle bundle,
    required Rect? anchor,
  }) {
    final items = tiles(pack: pack, bundle: bundle);
    final surfaceId = openSurfaceId;
    if (items == null || items.isEmpty || surfaceId == null) return null;
    final holding = _script?.heldItem != null;
    return Positioned.fill(
      child: TownSurfaceTray(
        semanticLabel: TownWording.surfaceTraySemantic,
        items: items,
        anchor: anchor,
        onItemTap: _act,
        onDismiss: close,
        onPutDown: holding ? () => _act(surfaceId) : null,
        putDownSemanticLabel: TownWording.putDownActionSemantic,
      ),
    );
  }

  /// The surface's rectangle on the screen, or null when it has none.
  Rect? anchorRect({
    required TownRoomVisualBundle bundle,
    required TownRoomCorner corner,
    required TownTimeBlock block,
    required List<int> cam,
    required double availW,
    required double availH,
    required double displayW,
    required double displayH,
    required double panX,
  }) {
    final surfaceId = openSurfaceId;
    final touchId = surfaceId == null ? null : touchAreaOf(surfaceId);
    if (touchId == null) return null;
    TownPicRect? rect = bundle.projectedRectForItemOrTouchArea(
      touchId,
      corner: corner,
      block: block,
    );
    if (rect == null) {
      for (final a in bundle.layout.touchAreas) {
        if (a.id == touchId) rect = (x: a.x, y: a.y, w: a.w, h: a.h);
      }
    }
    if (rect == null) return null;
    final camW = cam[2] > 0 ? cam[2].toDouble() : 1.0;
    final camH = cam[3] > 0 ? cam[3].toDouble() : 1.0;
    final offsetX = (availW - displayW) * 0.5 + panX;
    final offsetY = (availH - displayH) * 0.5;
    final left = offsetX + (rect.x - cam[0]) * displayW / camW;
    final top = offsetY + (rect.y - cam[1]) * displayH / camH;
    return Rect.fromLTWH(
      left,
      top,
      math.max(1, rect.w * displayW / camW),
      math.max(1, rect.h * displayH / camH),
    );
  }
}
