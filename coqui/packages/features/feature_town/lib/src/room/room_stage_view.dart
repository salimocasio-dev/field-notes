import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/house_door_guide.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/room/room_doorway_signs.dart';
import 'package:feature_town/src/room/room_sign_placements.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/room/room_touch_area_targets.dart';
import 'package:feature_town/src/room/town_3d_room_canvas_view.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_3d_canvas_feedback.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// How far a 2D room wider than the screen is slid: by hand if the learner has
/// dragged it, else following the kid.
double computeRoomPanX({
  required TownRoomVisualBundle bundle,
  required double maxPanX,
  required bool isListeningPrompt,
  required double playerX,
  required bool hasManualPan,
  required double manualPanX,
}) {
  if (bundle.is3dRoom) return 0.0;
  double autoPanX = 0.0;
  if (maxPanX > 0.5 && !isListeningPrompt) {
    final roomW = bundle.layout.sizeW.toDouble();
    double walkMinX = 24.0;
    double walkMaxX = math.max(walkMinX + 1.0, roomW - 24.0);
    if (bundle.layout.walkablePolygon.isNotEmpty) {
      var minX = bundle.layout.walkablePolygon.first.x;
      var maxX = minX;
      for (final pt in bundle.layout.walkablePolygon) {
        if (pt.x < minX) minX = pt.x;
        if (pt.x > maxX) maxX = pt.x;
      }
      if (maxX - minX > 1e-3) {
        walkMinX = minX;
        walkMaxX = maxX;
      }
    }
    final centerX = roomW * 0.5;
    if (playerX <= centerX) {
      final leftSpan = math.max(1.0, centerX - walkMinX);
      final frac = ((centerX - playerX) / leftSpan).clamp(0.0, 1.0);
      autoPanX = frac * maxPanX;
    } else {
      final rightSpan = math.max(1.0, walkMaxX - centerX);
      final frac = ((playerX - centerX) / rightSpan).clamp(0.0, 1.0);
      autoPanX = -frac * maxPanX;
    }
  }
  return (hasManualPan ? manualPanX : autoPanX).clamp(-maxPanX, maxPanX);
}

/// The room the stage shows.
@immutable
class RoomStageScene {
  const RoomStageScene({
    required this.snapshot,
    required this.pack,
    required this.bundle,
    required this.locale,
    required this.isListeningPrompt,
    required this.topNeed,
  });

  final TownSnapshot snapshot;
  final TownPack pack;
  final TownRoomVisualBundle bundle;
  final Locale locale;
  final bool isListeningPrompt;
  final NeedArea? topNeed;
}

/// The stage's size and the room the chrome around it leaves free.
@immutable
class RoomStageGeometry {
  const RoomStageGeometry({
    required this.availW,
    required this.availH,
    required this.displayW,
    required this.displayH,
    required this.padTop,
    required this.bottomOverlayClearY,
    required this.topHudClearPicY,
  });

  final double availW;
  final double availH;
  final double displayW;
  final double displayH;
  final double padTop;
  final double bottomOverlayClearY;
  final double topHudClearPicY;
}

/// The picture as it stands at build time.
@immutable
class RoomStagePicture {
  const RoomStagePicture({
    required this.pixels,
    required this.frame,
    required this.cam,
    required this.repaint,
    required this.cornerFadeOpacity,
    required this.reduceMotion,
    this.frame3d,
  });

  final Uint32List pixels;
  final StoryFrame frame;
  final List<int> cam;
  final Listenable repaint;
  final double cornerFadeOpacity;
  final bool reduceMotion;
  final Town3dFrameState? Function()? frame3d;
}

/// Live overlay positions, read again on each repaint.
@immutable
class RoomStageLive {
  const RoomStageLive({
    required this.frame,
    required this.cam,
    required this.corner,
    required this.panX,
    required this.topHudHeight,
    required this.npcHitRects,
    required this.npcDrawn,
    required this.hiddenDoorwayIds,
    required this.guidedDoorwayId,
    this.excludedTouchAreaIds = _emptySet,
    this.playerRect = _noRect,
    this.needBadge = _noRect,
    this.hideTownMapDoorways = _no,
    this.doorMode = _quietDoorMode,
    this.playerWorldPos = _noWorldPos,
    this.priorityHighlightTargetId = _noString,
    this.propStates = _emptyMap,
    this.scriptTargets = _noTargets,
  });

  final TownPicRect? Function() needBadge;
  static TownPicRect? _noRect() => null;
  static TownPoint? _noWorldPos() => null;
  static bool _no() => false;
  static HouseDoorMode _quietDoorMode() => HouseDoorMode.quiet;
  static String? _noString() => null;
  static Map<String, String> _emptyMap() => const <String, String>{};
  static Map<String, RoomTarget>? _noTargets() => null;

  static Set<String> _emptySet() => const <String>{};

  final StoryFrame Function() frame;
  final List<int> Function() cam;
  final TownRoomCorner Function() corner;
  final double Function(double maxPanX) panX;
  final double Function() topHudHeight;
  final Map<String, TownPicRect> Function() npcHitRects;
  final TownDrawnFigure? Function(String npcId) npcDrawn;
  final Set<String> Function() hiddenDoorwayIds;
  final String? Function() guidedDoorwayId;
  final Set<String> Function() excludedTouchAreaIds;
  final TownPicRect? Function() playerRect;
  final bool Function() hideTownMapDoorways;
  final HouseDoorMode Function() doorMode;
  final TownPoint? Function() playerWorldPos;
  final String? Function() priorityHighlightTargetId;
  final Map<String, String> Function() propStates;
  final Map<String, RoomTarget>? Function() scriptTargets;
}

/// What a tap on the stage does.
@immutable
class RoomStageTaps {
  const RoomStageTaps({
    required this.onTapPixel,
    this.onPointerDownPixel,
    required this.onNpcTapDown,
    required this.takeNpcTapDown,
    required this.onRoomTap,
  });

  final void Function(int dx, int dy) onTapPixel;
  final void Function(int dx, int dy)? onPointerDownPixel;

  /// Remembers where on a person the finger went down.
  final ValueChanged<Offset> onNpcTapDown;

  /// The remembered place, which is then forgotten.
  final Offset? Function() takeNpcTapDown;
  final ValueChanged<RoomTap> onRoomTap;
}

/// The room picture, tap targets, signs and sleep transition.
class RoomStageView extends StatelessWidget {
  const RoomStageView({
    super.key,
    required this.scene,
    required this.geometry,
    required this.picture,
    required this.live,
    required this.taps,
    required this.canOpenMap,
    required this.sleepTransitionActive,
  });

  final RoomStageScene scene;
  final RoomStageGeometry geometry;
  final RoomStagePicture picture;
  final RoomStageLive live;
  final RoomStageTaps taps;
  final bool canOpenMap;
  final bool sleepTransitionActive;

  @override
  Widget build(BuildContext context) {
    final RoomStageScene(:snapshot, :pack, :bundle, :locale, :topNeed) = scene;
    final RoomStageGeometry(:displayW, :displayH) = geometry;
    final building = pack.layout.buildingById(snapshot.currentBuildingId);
    final buildingLabel = building != null
        ? TownRoomTopBar.buildingLabel(building, pack)
        : (pack.signs['sign_${snapshot.currentBuildingId}'] ??
              TownWording.buildingFallbackLabel(snapshot.currentBuildingId));
    final statusSemantic = [
      TownWording.roomSceneSemantic(buildingLabel),
      TownWording.slumpSemantic(snapshot.slumpTier),
      if (topNeed != null) TownWording.needVisualSemantic(topNeed),
    ].join('. ');

    final frame = picture.frame;
    return SizedBox(
      width: displayW,
      height: displayH,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: picture.repaint,
              builder: (context, child) {
                final liveFrame = live.frame();
                final signPlacements = placeRoomSigns(
                  visibleSigns: visibleRoomSigns(
                    bundle: bundle,
                    cam: live.cam(),
                    frameW: liveFrame.w,
                    frameH: liveFrame.h,
                  ),
                  anchors: bundle.layout.signAnchors,
                  signs: pack.signs,
                  topHudClearPicY: geometry.topHudClearPicY,
                  frameH: liveFrame.h,
                );
                return TownSignOverlay(
                  key: TownRoomKeys.signOverlayKey,
                  sceneWidth: liveFrame.w,
                  sceneHeight: liveFrame.h,
                  signs: signPlacements,
                  textDirection: pack.language.uiTextDirection,
                  script: pack.language.script,
                  locale: locale,
                  child: child!,
                );
              },
              child: SizedBox(
                key: TownRoomKeys.stagePixelViewKey,
                width: displayW,
                height: displayH,
                child: AnimatedOpacity(
                  opacity: bundle.is3dRoom ? picture.cornerFadeOpacity : 1.0,
                  duration: (picture.reduceMotion || !bundle.is3dRoom)
                      ? Duration.zero
                      : TownMotion.cornerSwitchFade,
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: taps.onPointerDownPixel == null
                        ? null
                        : (event) {
                            final dx =
                                (event.localPosition.dx * frame.w / displayW)
                                    .floor()
                                    .clamp(0, math.max(0, frame.w - 1))
                                    .toInt();
                            final dy =
                                (event.localPosition.dy * frame.h / displayH)
                                    .floor()
                                    .clamp(0, math.max(0, frame.h - 1))
                                    .toInt();
                            taps.onPointerDownPixel!(dx, dy);
                          },
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTapUp: (details) {
                        final liveFrame = live.frame();
                        final dx =
                            (details.localPosition.dx * liveFrame.w / displayW)
                                .floor()
                                .clamp(0, math.max(0, liveFrame.w - 1))
                                .toInt();
                        final dy =
                            (details.localPosition.dy * liveFrame.h / displayH)
                                .floor()
                                .clamp(0, math.max(0, liveFrame.h - 1))
                                .toInt();
                        taps.onTapPixel(dx, dy);
                      },
                      child: bundle.is3dRoom && picture.frame3d != null
                          ? Town3dRoomCanvasView(
                              frame3d: picture.frame3d!,
                              width: displayW,
                              height: displayH,
                              repaint: picture.repaint,
                              semanticLabel: statusSemantic,
                            )
                          : FittedBox(
                              fit: BoxFit.fill,
                              child: PixelView(
                                pixels: picture.pixels,
                                width: frame.w,
                                height: frame.h,
                                repaint: picture.repaint,
                                onTapPixel: null,
                                semanticLabel: statusSemantic,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
            AnimatedBuilder(
              animation: picture.repaint,
              builder: (context, _) => _tapLayer(),
            ),
            if (sleepTransitionActive)
              TownRoomSleepOverlay(townDay: snapshot.townDay),
          ],
        ),
      ),
    );
  }

  /// The people and the doorways, where the picture shows them now.
  Widget _tapLayer() {
    final RoomStageScene(:snapshot, :pack, :bundle) = scene;
    final RoomStageGeometry(:availW, :displayW, :displayH) = geometry;
    final maxPanX = math.max(0.0, (displayW - availW) * 0.5);
    final panX = live.panX(maxPanX);
    final cam = live.cam();
    final camW = math.max(1.0, cam[2].toDouble()),
        camH = math.max(1.0, cam[3].toDouble());
    final scaleX = displayW / camW, scaleY = displayH / camH;
    Rect onStage(TownPicRect r) => Rect.fromLTWH(
      (r.x - cam[0]) * scaleX,
      (r.y - cam[1]) * scaleY,
      r.w * scaleX,
      r.h * scaleY,
    );
    final badge = live.needBadge();
    return RoomDoorwaySigns(
      scripted: live.scriptTargets() != null,
      viewport: RoomDoorwayViewport(
        availW: availW,
        availH: geometry.availH,
        displayW: displayW,
        displayH: displayH,
        panX: panX,
        topClearY: geometry.padTop + 8.0 + live.topHudHeight() + 6.0,
        bottomOverlayClearY: geometry.bottomOverlayClearY,
        cam: cam,
      ),
      bundle: bundle,
      pack: pack,
      locale: scene.locale,
      corner: live.corner(),
      block: snapshot.timeBlock,
      canOpenMap: canOpenMap,
      hiddenDoorwayIds: live.hiddenDoorwayIds(),
      guidedDoorwayId: live.guidedDoorwayId(),
      ignoreTaps: scene.isListeningPrompt,
      hideTownMapDoorways: live.hideTownMapDoorways(),
      doorMode: live.doorMode(),
      playerWorldPos: live.playerWorldPos(),
      reduceMotion: picture.reduceMotion,
      needBadge: badge == null ? null : onStage(badge),
      characterRects: [
        for (final r in [...live.npcHitRects().values, ?live.playerRect()])
          onStage(r),
      ],
      onTapDoorway: (doorway) => taps.onRoomTap(RoomTapDoor(doorway)),
      under: [
        ...buildRoomTouchAreaTargets(
          timeBlock: snapshot.timeBlock,
          bundle: bundle,
          corner: live.corner(),
          propStates: live.propStates(),
          excludedTouchAreaIds: live.excludedTouchAreaIds(),
          availW: availW,
          availH: geometry.availH,
          displayW: displayW,
          displayH: displayH,
          cam: cam,
          camW: camW,
          camH: camH,
          panX: panX,
        ),
        for (final entry in live.npcHitRects().entries)
          if (pack.npcs[entry.key] != null)
            PositionedDirectional(
              start: (entry.value.x - cam[0]) * displayW / camW,
              top: (entry.value.y - cam[1]) * displayH / camH,
              width: entry.value.w * displayW / camW,
              height: entry.value.h * displayH / camH,
              child: IgnorePointer(
                ignoring: scene.isListeningPrompt,
                child: Semantics(
                  button: true,
                  label: TownWording.tapNpcSemantic(pack.npcs[entry.key]!.name),
                  child: GestureDetector(
                    key: TownRoomKeys.npcKey(entry.key),
                    behavior: HitTestBehavior.translucent,
                    onTapDown: bundle.is3dRoom
                        ? (details) => taps.onNpcTapDown(details.localPosition)
                        : null,
                    onTap: () => _tapNpc(entry.key, entry.value, camW, camH),
                  ),
                ),
              ),
            ),
      ],
    );
  }

  /// A tap on a person's box. In a 3D room a tap that misses the drawn figure
  /// and lands on something else goes to that thing.
  void _tapNpc(String npcId, TownPicRect rect, double camW, double camH) {
    final bundle = scene.bundle;
    final localTap = taps.takeNpcTapDown();
    if (bundle.is3dRoom && localTap != null) {
      final px = rect.x + localTap.dx * camW / geometry.displayW;
      final py = rect.y + localTap.dy * camH / geometry.displayH;
      final cam = live.cam();
      final frame = live.frame();
      void forwardPixelTap() => taps.onTapPixel(
        ((px - cam[0]) * frame.w / camW).round(),
        ((py - cam[1]) * frame.h / camH).round(),
      );
      final propStates = live.propStates();
      final excluded = live.excludedTouchAreaIds();
      final priorityHit = TownNpcPoses.hitPriority3dTarget(
        bundle,
        px,
        py,
        priorityHighlightTargetId: live.priorityHighlightTargetId(),
        corner: live.corner(),
        block: scene.snapshot.timeBlock,
        npcHitRects: live.npcHitRects(),
        excludedTouchAreaIds: excluded,
        propStates: propStates,
        targets: live.scriptTargets(),
      );
      if (priorityHit != null) {
        forwardPixelTap();
        return;
      }
      final drawn = live.npcDrawn(npcId);
      if (drawn != null &&
          !townFigureNear(drawn, px, py, pad: 6) &&
          bundle.hitTest3d(
                px,
                py,
                corner: live.corner(),
                block: scene.snapshot.timeBlock,
                excludedTouchAreaIds: excluded,
                propStates: propStates,
              ) !=
              null) {
        forwardPixelTap();
        return;
      }
    }
    taps.onRoomTap(RoomTapNpc(npcId, rect));
  }
}
