import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:material_ui/material_ui.dart';

/// Builds translucent keyed [Listener] targets over each visible room touch
/// area so tests can tap them directly through [RoomStageView]'s tap handler.
List<Widget> buildRoomTouchAreaTargets({
  required TownTimeBlock timeBlock,
  required TownRoomVisualBundle bundle,
  required TownRoomCorner corner,
  required Map<String, String> propStates,
  required Set<String> excludedTouchAreaIds,
  required double availW,
  required double availH,
  required double displayW,
  required double displayH,
  required List<int> cam,
  required double camW,
  required double camH,
  required double panX,
}) {
  final stageOffsetX = (availW - displayW) * 0.5 + panX;
  final stageOffsetY = (availH - displayH) * 0.5;
  final visLeft = math.max(0.0, -stageOffsetX);
  final visRight = math.min(displayW, availW - stageOffsetX);
  final visTop = math.max(0.0, -stageOffsetY);
  final visBottom = math.min(displayH, availH - stageOffsetY);

  final rects = <String, TownPicRect>{};
  final scene3d = bundle.scene3d;
  if (scene3d != null) {
    final bake = scene3d.bakeFor(timeBlock, corner);
    if (propStates.isEmpty) {
      for (final entry in bake.touchRects.entries) {
        if (!excludedTouchAreaIds.contains(entry.key)) {
          rects[entry.key] = entry.value;
        }
      }
    } else {
      for (final t in scene3d.resolveHitTargets(bake, propStates: propStates)) {
        final id = t.touchAreaId;
        if (id != null && !excludedTouchAreaIds.contains(id)) {
          rects[id] = t.screenRect(bake.engine.W, bake.engine.H);
        }
      }
    }
  } else {
    for (final area in bundle.layout.touchAreas) {
      if (!excludedTouchAreaIds.contains(area.id)) {
        rects[area.id] = (x: area.x, y: area.y, w: area.w, h: area.h);
      }
    }
  }

  final widgets = <Widget>[];
  for (final entry in rects.entries) {
    final r = entry.value;
    final left = ((r.x - cam[0]) * displayW / camW).clamp(visLeft, visRight);
    final top = ((r.y - cam[1]) * displayH / camH).clamp(visTop, visBottom);
    final right = ((r.x + r.w - cam[0]) * displayW / camW).clamp(
      visLeft,
      visRight,
    );
    final bottom = ((r.y + r.h - cam[1]) * displayH / camH).clamp(
      visTop,
      visBottom,
    );
    final w = right - left;
    final h = bottom - top;
    if (w < 1.0 || h < 1.0) continue;
    widgets.add(
      PositionedDirectional(
        start: left,
        top: top,
        width: w,
        height: h,
        child: Listener(
          key: TownRoomKeys.touchAreaKey(entry.key),
          behavior: HitTestBehavior.translucent,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
  return widgets;
}
