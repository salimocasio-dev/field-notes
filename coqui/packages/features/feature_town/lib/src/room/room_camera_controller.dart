import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// Owns a Town room's camera: corner, zoom, follow focus, and drag pan.
///
/// Plain state and math. The screen keeps the widgets, repaints, and the
/// corner-switch fade.
class RoomCameraController {
  /// How far above the player's feet the follow-cam aims, in picture px.
  static const double _followLift = 66.0;

  /// Dead-zone inset on every side, as a share of the crop's width and height.
  static const double _deadZoneInset = 0.20;

  TownRoomCorner _corner = TownRoomCorner.se;
  bool _cornerPinnedByUser = false;
  int _zoom = 1;
  bool _zoomPinnedByUser = false;
  double? _focusX;
  double? _focusY;
  double _panPicX = 0.0;
  double _panPicY = 0.0;
  bool _instantMove = false;
  bool _easingFocus = false;
  bool _easingPan = false;
  bool _panFramePending = false;

  /// Another camera step is needed, including after the drag offset snaps.
  bool get isSettling => _easingFocus || _easingPan || _panFramePending;

  /// Active 3D diorama corner.
  TownRoomCorner get corner => _corner;

  /// Whether the user chose the corner, which stops auto-turn for the visit.
  bool get cornerPinnedByUser => _cornerPinnedByUser;

  /// Whole-number zoom: `1` (overview) or `2` (follow-cam).
  int get zoom => _zoom;

  /// Whether the user chose the zoom.
  bool get zoomPinnedByUser => _zoomPinnedByUser;

  /// Drag offset from the follow view, in picture px.
  double get panPicX => _panPicX;

  /// Drag offset from the follow view, in picture px.
  double get panPicY => _panPicY;

  /// Back to the entry view of a new room.
  void resetForRoom({required bool is3d}) {
    _corner = TownRoomCorner.se;
    _cornerPinnedByUser = false;
    _zoom = is3d ? 2 : 1;
    _zoomPinnedByUser = false;
    resetFocus();
    _resetPan();
  }

  /// Forgets the eased follow focus, so the next camera snaps to its target.
  void resetFocus() {
    _focusX = null;
    _focusY = null;
    _easingFocus = false;
  }

  /// Sets the zoom, clamped to 1 or 2. Returns whether it changed.
  bool setZoom(int zoom, {bool pin = true}) {
    final next = zoom <= 1 ? 1 : 2;
    _zoomPinnedByUser = pin;
    if (next == _zoom) return false;
    _zoom = next;
    _resetPan();
    resetFocus();
    return true;
  }

  /// Unless the user pinned a zoom: the whole room while a listening prompt is
  /// up, and the follow-cam otherwise.
  void applyPromptZoom({required bool listening}) {
    if (_zoomPinnedByUser) return;
    setZoom(listening ? 1 : 2, pin: false);
  }

  /// Sets the corner. Returns whether it changed.
  bool setCorner(TownRoomCorner c, {required bool pin}) {
    _cornerPinnedByUser = pin;
    if (c == _corner) return false;
    _corner = c;
    _resetPan();
    resetFocus();
    return true;
  }

  /// The corner to turn to now that the player has stopped at `(lx, ly)`, or
  /// `null` to stay.
  TownRoomCorner? cornerAfterWalkStop(
    TownRoomVisualBundle bundle,
    double lx,
    double ly,
  ) {
    if (!bundle.is3dRoom || !bundle.supportsCornerTurn || _cornerPinnedByUser) {
      return null;
    }
    final suggested = bundle.scene3d.suggestCornerForPlayer(lx, ly, _corner);
    return suggested == _corner ? null : suggested;
  }

  /// Records an instant (reduced-motion) player move, so the next [computeCam]
  /// checks the pan against the dead zone as if the player had walked there.
  void noteInstantMove() {
    _instantMove = true;
  }

  /// Moves the pan by a drag of `(screenDx, screenDy)` on a stage [displayW]
  /// wide that shows [cam]. The next [computeCam] clamps it.
  void dragBy({
    required double screenDx,
    required double screenDy,
    required double displayW,
    required List<int> cam,
  }) {
    if (_zoom != 2 || displayW <= 0) return;
    _easingPan = false;
    _panFramePending = false;
    final k = cam[2] / displayW;
    // Dragging right shows what is to the left.
    _panPicX -= screenDx * k;
    _panPicY -= screenDy * k;
  }

  /// This frame's camera `[x, y, w, h]` in picture coordinates. Each call
  /// advances the follow easing and the pan reset by one step.
  List<int> computeCam({
    required TownRoomVisualBundle bundle,
    required StoryFrame frame,
    required double playerX,
    required double playerY,
    required TownTimeBlock block,
    required bool reduceMotion,
    required bool walking,
    int? viewW,
    int? viewH,
    TownPoint? focusTargetPic,
    bool portrait = false,
    double stepScale = 1.0,
  }) {
    final wasEasingPan = _easingPan;
    _easingPan = false;
    _panFramePending = false;
    _easingFocus = false;
    if (!bundle.is3dRoom) {
      return bundle.runtime.cameraAt(playerX, playerY, zoom: 1, frame: frame);
    }

    final effW = viewW ?? frame.w;
    final effH = viewH ?? frame.h;

    List<int> camAt(double focusX, double focusY, {required bool overview}) =>
        bundle.cameraAt(
          playerX,
          playerY,
          zoom: 1,
          frame: frame,
          corner: _corner,
          focusPicX: focusX,
          focusPicY: focusY,
          block: block,
          overview: overview,
          viewW: effW,
          viewH: effH,
        );

    if (_zoom <= 1 && (focusTargetPic == null || effW >= bundle.pictureW)) {
      final centerX = bundle.pictureW * 0.5;
      final centerY = bundle.pictureH * 0.5;
      _focusX = centerX;
      _focusY = centerY;
      return camAt(centerX, centerY, overview: true);
    }

    final proj = bundle.projectFloorPoint(
      playerX,
      playerY,
      corner: _corner,
      block: block,
    );
    final aimX = proj.x;
    final aimY = proj.y - _followLift;
    final floorBounds = portrait
        ? bundle.scene3d.bakeFor(block, _corner).canvasScene.floorBounds
        : null;
    final double targetX;
    final double targetY;
    if (floorBounds != null) {
      targetX = _fitSubjects(
        floorBounds.center.dx * 0.42 +
            aimX * 0.38 +
            (focusTargetPic?.x ?? floorBounds.center.dx) * 0.20,
        effW,
        aimX,
        focusTargetPic?.x ?? aimX,
      );
      targetY = _fitSubjects(
        (aimY + (focusTargetPic?.y ?? floorBounds.center.dy)) / 2,
        effH,
        proj.y,
        focusTargetPic?.y ?? aimY,
      );
    } else if (focusTargetPic != null) {
      targetX = ((aimX + focusTargetPic.x) * 0.5)
          .clamp(aimX - effW * 0.36, aimX + effW * 0.36)
          .toDouble();
      targetY = (aimY + focusTargetPic.y) * 0.5;
    } else {
      // Lean toward the picture centre so more of the room stays in view.
      targetX = aimX * 0.55 + (bundle.pictureW * 0.5) * 0.45;
      targetY = aimY * 0.65 + (bundle.pictureH * 0.5) * 0.35;
    }
    _easeFocus(targetX, targetY, snap: reduceMotion, stepScale: stepScale);
    final focusX = floorBounds == null
        ? _focusX!
        : _fitSubjects(_focusX!, effW, aimX, focusTargetPic?.x ?? aimX);
    final focusY = floorBounds == null
        ? _focusY!
        : _fitSubjects(_focusY!, effH, proj.y, focusTargetPic?.y ?? aimY);

    final base = camAt(focusX, focusY, overview: false);
    if (_zoom <= 1) return base;
    _panPicX = _clampPan(
      _panPicX,
      baseAt: base[0],
      view: base[2],
      picture: bundle.pictureW,
      margin: bundle.scene3d.marginX,
    );
    _panPicY = _clampPan(
      _panPicY,
      baseAt: base[1],
      view: base[3],
      picture: bundle.pictureH,
      margin: bundle.scene3d.marginY,
    );
    // The pan starts at the centre of the clamped view, not at the follow focus,
    // which can lie past the margins.
    final cam = camAt(
      base[0] + base[2] / 2 + _panPicX,
      base[1] + base[3] / 2 + _panPicY,
      overview: false,
    );

    final moved = walking || _instantMove;
    _instantMove = false;
    if ((moved || wasEasingPan) && _outsideDeadZone(cam, aimX, aimY)) {
      if (reduceMotion) {
        _resetPan();
        return base;
      }
      final oldX = _panPicX;
      final oldY = _panPicY;
      _panPicX = _easePan(oldX, stepScale: stepScale);
      _panPicY = _easePan(oldY, stepScale: stepScale);
      _easingPan = _panPicX != 0.0 || _panPicY != 0.0;
      // This crop used the previous offsets. Publish the new crop even if
      // the easing just snapped both offsets to zero.
      _panFramePending = oldX != _panPicX || oldY != _panPicY;
    }
    return cam;
  }

  static double _fitSubjects(double center, int span, double a, double b) {
    final half = span * 0.47;
    final left = math.max(a, b) - half;
    final right = math.min(a, b) + half;
    if (left <= right) return center.clamp(left, right);
    // At extreme separation, retain the player and as much of the focus
    // target's side of the room as the crop allows.
    return a + (b > a ? half : -half);
  }

  void _resetPan() {
    _panPicX = 0.0;
    _panPicY = 0.0;
    _easingPan = false;
    _panFramePending = false;
  }

  void _easeFocus(
    double targetX,
    double targetY, {
    required bool snap,
    double stepScale = 1.0,
  }) {
    final fromX = _focusX;
    final fromY = _focusY;
    if (!snap && fromX != null && fromY != null) {
      final dx = targetX - fromX;
      final dy = targetY - fromY;
      if (dx.abs() >= 0.5 || dy.abs() >= 0.5) {
        final k = stepScale <= 0.0
            ? 0.0
            : (1.0 - math.pow(1.0 - 0.30, stepScale)).toDouble();
        _focusX = fromX + dx * k;
        _focusY = fromY + dy * k;
        _easingFocus = true;
        return;
      }
    }
    _focusX = targetX;
    _focusY = targetY;
  }

  /// Keeps [pan] within what moves the crop from [baseAt] to the margin limits
  /// that [TownRoomVisualBundle.cameraAt] applies on this axis.
  static double _clampPan(
    double pan, {
    required int baseAt,
    required int view,
    required int picture,
    required int margin,
  }) {
    if (view >= picture) return 0.0;
    final hasMargins = picture - 2 * margin >= view;
    final minAt = hasMargins ? margin : 0;
    final maxAt = hasMargins
        ? picture - margin - view
        : math.max(0, picture - view);
    return pan.clamp(minAt - baseAt, maxAt - baseAt).toDouble();
  }

  static bool _outsideDeadZone(List<int> cam, double x, double y) {
    final insetX = cam[2] * _deadZoneInset;
    final insetY = cam[3] * _deadZoneInset;
    return x < cam[0] + insetX ||
        x > cam[0] + cam[2] - insetX ||
        y < cam[1] + insetY ||
        y > cam[1] + cam[3] - insetY;
  }

  static double _easePan(double pan, {double stepScale = 1.0}) {
    final factor = stepScale <= 0.0
        ? 1.0
        : math.pow(0.70, stepScale).toDouble();
    final next = pan * factor;
    return next.abs() < 0.5 ? 0.0 : next;
  }
}
