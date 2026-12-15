import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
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
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/gestures.dart' show computeHitSlop, kPrimaryButton;
import 'package:material_ui/material_ui.dart';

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
    required this.topHudClearY,
  });

  final double availW;
  final double availH;
  final double displayW;
  final double displayH;
  final double padTop;
  final double bottomOverlayClearY;
  final double topHudClearY;

  double topHudClearInFrame(int frameHeight) =>
      math.max(0.0, topHudClearY - (availH - displayH) / 2) *
      frameHeight /
      displayH;
}

/// The picture as it stands at build time.
@immutable
class RoomStagePicture {
  const RoomStagePicture({
    required this.repaint,
    required this.cornerFadeOpacity,
    required this.reduceMotion,
    required this.frame3d,
    this.prewarmEntries,
  });

  final Listenable repaint;
  final double cornerFadeOpacity;
  final bool reduceMotion;
  final Town3dFrameState? Function() frame3d;
  final Town3dPrewarmCollector? prewarmEntries;
}

/// Live overlay positions, read again on each repaint.
@immutable
class RoomStageLive {
  const RoomStageLive({
    required this.frame,
    required this.cam,
    required this.corner,
    required this.panX,
    required this.npcHitRects,
    required this.hiddenDoorwayIds,
    required this.guidedDoorwayId,
    this.excludedTouchAreaIds = _emptySet,
    this.playerRect = _noRect,
    this.needBadge = _noRect,
    this.hideTownMapDoorways = _no,
    this.doorMode = _quietDoorMode,
    this.playerWorldPos = _noWorldPos,
    this.propStates = _emptyMap,
    this.scriptTargets = _noTargets,
    this.hideDoorTags = _no,
    this.tappedDoorwayId = _noStr,
    this.lockedDoorwayId = _noStr,
    this.suppressedDoorwayIds = _emptySet,
  });

  final TownPicRect? Function() needBadge;
  static TownPicRect? _noRect() => null;
  static TownPoint? _noWorldPos() => null;
  static String? _noStr() => null;
  static bool _no() => false;
  static HouseDoorMode _quietDoorMode() => HouseDoorMode.quiet;
  static Map<String, String> _emptyMap() => const <String, String>{};
  static Map<String, RoomTarget>? _noTargets() => null;

  static Set<String> _emptySet() => const <String>{};

  final StoryFrame Function() frame;
  final List<int> Function() cam;
  final TownRoomCorner Function() corner;
  final double Function(double maxPanX) panX;
  final Map<String, TownPicRect> Function() npcHitRects;
  final Set<String> Function() hiddenDoorwayIds;
  final String? Function() guidedDoorwayId;
  final Set<String> Function() excludedTouchAreaIds;
  final TownPicRect? Function() playerRect;
  final bool Function() hideTownMapDoorways;
  final HouseDoorMode Function() doorMode;
  final TownPoint? Function() playerWorldPos;
  final Map<String, String> Function() propStates;
  final Map<String, RoomTarget>? Function() scriptTargets;
  final bool Function() hideDoorTags;
  final String? Function() tappedDoorwayId;
  final String? Function() lockedDoorwayId;
  final Set<String> Function() suppressedDoorwayIds;
}

/// What a tap on the stage does.
@immutable
class RoomStageTaps {
  const RoomStageTaps({
    required this.onPointerDownPixel,
    required this.onGestureTap,
    required this.cancelGestureTap,
    required this.validateGestureTap,
    required this.onRoomTap,
  });

  final void Function(int dx, int dy, String? overlayNpcId, TownPoint? point)
  onPointerDownPixel;
  final VoidCallback onGestureTap;
  final VoidCallback cancelGestureTap;
  final VoidCallback validateGestureTap;
  final ValueChanged<RoomTap> onRoomTap;
}

/// The room picture, tap targets, signs and sleep transition.
class RoomStageView extends StatefulWidget {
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
  State<RoomStageView> createState() => _RoomStageViewState();
}

class _RoomStageViewState extends State<RoomStageView> {
  final _stage = GlobalKey();
  final _pointers = <int>{};
  Offset? _down;

  RoomStageScene get scene => widget.scene;
  RoomStageGeometry get geometry => widget.geometry;
  RoomStagePicture get picture => widget.picture;
  RoomStageLive get live => widget.live;
  RoomStageTaps get taps => widget.taps;

  @override
  void initState() {
    super.initState();
    picture.repaint.addListener(_validateTap);
  }

  @override
  void didUpdateWidget(RoomStageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (picture.repaint != oldWidget.picture.repaint) {
      oldWidget.picture.repaint.removeListener(_validateTap);
      oldWidget.taps.cancelGestureTap();
      picture.repaint.addListener(_validateTap);
    }
    _validateTap();
  }

  @override
  void dispose() {
    picture.repaint.removeListener(_validateTap);
    taps.cancelGestureTap();
    super.dispose();
  }

  void _validateTap() => taps.validateGestureTap();

  Widget _tapSurface({required Widget child, String? npcId}) => Listener(
    onPointerDown: (event) {
      // This listener is hit before the ancestor that tracks all pointers.
      if (_pointers.isNotEmpty || event.buttons != kPrimaryButton) return;
      final stage = _stage.currentContext!.findRenderObject()! as RenderBox;
      final local = stage.globalToLocal(event.position);
      final frame = live.frame();
      final rendered = picture.frame3d();
      final point = scene.bundle.is3dRoom && rendered != null
          ? (
              x:
                  rendered.cam[0] +
                  local.dx * rendered.cam[2] / stage.size.width,
              y:
                  rendered.cam[1] +
                  local.dy * rendered.cam[3] / stage.size.height,
            )
          : null;
      final dx = (local.dx * frame.w / stage.size.width).floor().clamp(
        0,
        math.max(0, frame.w - 1),
      );
      final dy = (local.dy * frame.h / stage.size.height).floor().clamp(
        0,
        math.max(0, frame.h - 1),
      );
      taps.onPointerDownPixel(dx.toInt(), dy.toInt(), npcId, point);
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTapUp: (_) => taps.onGestureTap(),
      onTapCancel: taps.cancelGestureTap,
      child: child,
    ),
  );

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

    return Listener(
      onPointerDown: (event) {
        if (_pointers.isEmpty) _down = event.position;
        _pointers.add(event.pointer);
        if (_pointers.length > 1) taps.cancelGestureTap();
      },
      onPointerMove: (event) {
        final down = _down;
        if (down != null &&
            (event.position - down).distance >
                computeHitSlop(
                  event.kind,
                  MediaQuery.maybeGestureSettingsOf(context),
                )) {
          taps.cancelGestureTap();
          _down = null;
        }
      },
      onPointerUp: (event) => _pointers.remove(event.pointer),
      onPointerCancel: (event) {
        _pointers.remove(event.pointer);
        taps.cancelGestureTap();
      },
      child: SizedBox(
        key: _stage,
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
                    topHudClearPicY: geometry.topHudClearInFrame(liveFrame.h),
                    frameH: liveFrame.h,
                    frameW: liveFrame.w,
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
                  key: TownRoomKeys.stageViewKey,
                  width: displayW,
                  height: displayH,
                  child: AnimatedOpacity(
                    opacity: bundle.is3dRoom ? picture.cornerFadeOpacity : 1.0,
                    duration: (picture.reduceMotion || !bundle.is3dRoom)
                        ? Duration.zero
                        : TownMotion.cornerSwitchFade,
                    child: _tapSurface(
                      child: Town3dRoomCanvasView(
                        frame3d: picture.frame3d,
                        width: displayW,
                        height: displayH,
                        repaint: picture.repaint,
                        semanticLabel: statusSemantic,
                        prewarmEntries: picture.prewarmEntries,
                      ),
                    ),
                  ),
                ),
              ),
              AnimatedBuilder(
                animation: picture.repaint,
                builder: (context, _) => _tapLayer(),
              ),
              if (widget.sleepTransitionActive)
                TownRoomSleepOverlay(townDay: snapshot.townDay),
            ],
          ),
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
    final rendered = picture.frame3d();
    final badge = live.needBadge();
    final avoid = <Rect>[
      if (rendered != null) ...[
        for (final r in Town3dCanvasFeedback.bubbleRects(rendered))
          onStage((x: r.left, y: r.top, w: r.width, h: r.height)),
        for (final hit in bundle.scene3d.resolveHitTargets(
          rendered.bake,
          propStates: rendered.propStates,
        ))
          if (hit.doorwayId == null &&
              hit.touchAreaId != null &&
              !live.excludedTouchAreaIds().contains(hit.touchAreaId))
            () {
              final box = onStage(
                hit.screenRect(rendered.bake.width, rendered.bake.height),
              );
              return Rect.fromCenter(
                center: box.center,
                width: math.min(box.width, 32.0),
                height: math.min(box.height, 28.0),
              );
            }(),
      ],
    ];
    return RoomDoorwaySigns(
      viewport: RoomDoorwayViewport(
        availW: availW,
        availH: geometry.availH,
        displayW: displayW,
        displayH: displayH,
        panX: panX,
        topClearY: geometry.topHudClearY,
        bottomOverlayClearY: geometry.bottomOverlayClearY,
        cam: cam,
      ),
      bundle: bundle,
      pack: pack,
      locale: scene.locale,
      corner: live.corner(),
      block: snapshot.timeBlock,
      canOpenMap: widget.canOpenMap,
      hiddenDoorwayIds: live.hiddenDoorwayIds(),
      guidedDoorwayId: live.guidedDoorwayId(),
      ignoreTaps: scene.isListeningPrompt,
      hideTownMapDoorways: live.hideTownMapDoorways(),
      hideAllTags: live.hideDoorTags(),
      doorMode: live.doorMode(),
      playerWorldPos: live.playerWorldPos(),
      tappedDoorwayId: live.tappedDoorwayId(),
      lockedDoorwayId: live.lockedDoorwayId(),
      suppressedDoorwayIds: live.suppressedDoorwayIds(),
      reduceMotion: picture.reduceMotion,
      needBadge: badge == null ? null : onStage(badge),
      avoidRects: avoid,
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
                  onTap: scene.isListeningPrompt
                      ? null
                      : () =>
                            taps.onRoomTap(RoomTapNpc(entry.key, entry.value)),
                  child: KeyedSubtree(
                    key: TownRoomKeys.npcKey(entry.key),
                    child: _tapSurface(
                      npcId: entry.key,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
