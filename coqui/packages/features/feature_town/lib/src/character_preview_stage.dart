import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

class _FrameNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

class _StageGroundPainter extends CustomPainter {
  const _StageGroundPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    const dash = 4.0;
    const gap = 3.0;
    var x = 0.0;
    final y = size.height / 2;
    while (x < size.width) {
      final x2 = (x + dash).clamp(0.0, size.width);
      canvas.drawLine(Offset(x, y), Offset(x2, y), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_StageGroundPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Live 14 fps pixel-art Character Creator stage using [PixelView].
class CharacterPreviewStage extends StatefulWidget {
  const CharacterPreviewStage({
    super.key,
    required this.appearance,
    required this.direction,
    required this.pose,
    this.spritePack,
    this.onTurnLeft,
    this.onTurnRight,
    this.onPoseChanged,
    this.showControls = true,
    this.reduceMotion = false,
    this.onFrameRendered,
  });

  static const Key turnLeftKey = ValueKey<String>(
    'town_creator_stage_turn_left',
  );
  static const Key turnRightKey = ValueKey<String>(
    'town_creator_stage_turn_right',
  );
  static const Key poseToggleKey = ValueKey<String>(
    'town_creator_stage_pose_toggle',
  );
  static const Key dragRotateKey = ValueKey<String>(
    'town_creator_stage_drag_rotate',
  );

  final CharacterAppearance appearance;
  final CreatorDirection direction;
  final CreatorPose pose;
  final CreatorSpritePack? spritePack;
  final VoidCallback? onTurnLeft;
  final VoidCallback? onTurnRight;
  final ValueChanged<CreatorPose>? onPoseChanged;
  final bool showControls;
  final bool reduceMotion;
  final ValueChanged<Uint32List>? onFrameRendered;

  @override
  State<CharacterPreviewStage> createState() => CharacterPreviewStageState();
}

class CharacterPreviewStageState extends State<CharacterPreviewStage>
    with SingleTickerProviderStateMixin {
  static const int _spriteW = 48;
  static const int _spriteH = 64;
  static const int _frameIntervalMicros = 1000000 ~/ 14;
  static const int _idleFrameMicros = 250000;
  static const int _walkFrameMicros = 100000;
  static const double _dragTurnThresholdPx = 36.0;

  final Uint32List _pixels = Uint32List(_spriteW * _spriteH);
  final _FrameNotifier _repaint = _FrameNotifier();
  late final Ticker _ticker;
  int _lastTickBucket = -1;
  int _lastFrameIndex = -1;
  bool _hasRendered = false;
  double _dragAccumX = 0.0;

  /// Current composited `0xAABBGGRR` buffer (48 × 64) for inspection in tests.
  @visibleForTesting
  Uint32List get currentPixels => _pixels;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasRendered) {
      _renderFrame(elapsedMicros: 0, force: true);
    }
    _syncTicker();
  }

  @override
  void didUpdateWidget(CharacterPreviewStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        oldWidget.appearance != widget.appearance ||
        oldWidget.direction != widget.direction ||
        oldWidget.pose != widget.pose ||
        !identical(oldWidget.spritePack, widget.spritePack) ||
        oldWidget.reduceMotion != widget.reduceMotion;
    if (changed) {
      if (oldWidget.pose != widget.pose) {
        _lastTickBucket = -1;
        _lastFrameIndex = -1;
        if (_ticker.isActive) {
          _ticker.stop();
        }
      }
      _renderFrame(elapsedMicros: 0, force: true);
      _syncTicker();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  bool get _effectiveReduceMotion =>
      widget.reduceMotion ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  bool get _shouldAnimate =>
      widget.spritePack != null &&
      !(_effectiveReduceMotion && widget.pose == CreatorPose.idle);

  void _syncTicker() {
    if (!mounted) return;
    if (_shouldAnimate) {
      if (!_ticker.isActive) {
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final elapsedMicros = elapsed.inMicroseconds;
    final bucket = elapsedMicros ~/ _frameIntervalMicros;
    if (bucket == _lastTickBucket && _hasRendered) return;
    _lastTickBucket = bucket;
    _renderFrame(elapsedMicros: elapsedMicros, force: false);
  }

  void _renderFrame({required int elapsedMicros, required bool force}) {
    final pack = widget.spritePack;
    if (pack == null) return;

    final int frameCount = widget.pose == CreatorPose.walk ? 6 : 2;
    final int frameStepMicros = widget.pose == CreatorPose.walk
        ? _walkFrameMicros
        : _idleFrameMicros;
    final bool holdStill =
        _effectiveReduceMotion && widget.pose == CreatorPose.idle;
    final int frameIndex = holdStill
        ? 0
        : (elapsedMicros ~/ frameStepMicros) % frameCount;

    if (!force && _hasRendered && frameIndex == _lastFrameIndex) return;
    _lastFrameIndex = frameIndex;
    _hasRendered = true;

    CharacterCompositor.compose(
      pack: pack,
      rawAppearance: widget.appearance,
      direction: widget.direction,
      pose: widget.pose,
      frameIndex: frameIndex,
      out: _pixels,
    );
    _repaint.notify();
    widget.onFrameRendered?.call(_pixels);
  }

  void _handleDragStart(DragStartDetails details) {
    _dragAccumX = 0.0;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    _dragAccumX += details.delta.dx;
    while (_dragAccumX >= _dragTurnThresholdPx) {
      _dragAccumX -= _dragTurnThresholdPx;
      widget.onTurnLeft?.call();
    }
    while (_dragAccumX <= -_dragTurnThresholdPx) {
      _dragAccumX += _dragTurnThresholdPx;
      widget.onTurnRight?.call();
    }
  }

  void _handleDragReset([DragEndDetails? _]) {
    _dragAccumX = 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final semanticSummary = TownWording.previewDescription(
      widget.direction,
      widget.pose,
    );
    final canDragRotate =
        widget.showControls &&
        (widget.onTurnLeft != null || widget.onTurnRight != null);

    final stageStack = Stack(
      children: [
        const PositionedDirectional(
          top: 195,
          start: 87,
          end: 87,
          height: 1,
          child: ExcludeSemantics(
            child: CustomPaint(
              painter: _StageGroundPainter(color: NocheColors.lessonLine),
            ),
          ),
        ),
        PositionedDirectional(
          top: 10,
          start: 0,
          end: 0,
          child: Center(
            child: SizedBox(
              width: 144,
              height: 192,
              child: widget.spritePack == null
                  ? Semantics(
                      image: true,
                      label: semanticSummary,
                      child: const SizedBox.expand(),
                    )
                  : PixelView(
                      pixels: _pixels,
                      width: _spriteW,
                      height: _spriteH,
                      repaint: _repaint,
                      semanticLabel: semanticSummary,
                    ),
            ),
          ),
        ),
        if (widget.showControls) ...[
          PositionedDirectional(
            start: 24,
            top: 84,
            child: _StageTurnButton(
              key: CharacterPreviewStage.turnLeftKey,
              semanticLabel: TownWording.turnLeft,
              flipIcon: false,
              onPressed: widget.onTurnLeft,
            ),
          ),
          PositionedDirectional(
            end: 24,
            top: 84,
            child: _StageTurnButton(
              key: CharacterPreviewStage.turnRightKey,
              semanticLabel: TownWording.turnRight,
              flipIcon: true,
              onPressed: widget.onTurnRight,
            ),
          ),
          PositionedDirectional(
            bottom: 8,
            start: 0,
            end: 0,
            child: Center(
              child: SizedBox(
                width: 176,
                child: NocheSegmented<CreatorPose>(
                  key: CharacterPreviewStage.poseToggleKey,
                  padding: EdgeInsetsDirectional.zero,
                  backgroundColor: NocheColors.panel,
                  semanticLabel: TownWording.poseGroup,
                  selected: widget.pose,
                  onChanged: (pose) => widget.onPoseChanged?.call(pose),
                  options: const [
                    NocheSegmentOption<CreatorPose>(
                      value: CreatorPose.idle,
                      label: TownWording.poseIdle,
                    ),
                    NocheSegmentOption<CreatorPose>(
                      value: CreatorPose.walk,
                      label: TownWording.poseWalk,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );

    return Container(
      height: 264,
      decoration: BoxDecoration(
        color: NocheColors.lessonGround,
        border: Border.all(color: NocheColors.line, width: 1),
        borderRadius: BorderRadius.circular(NocheSize.cardRadius),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(NocheSize.cardRadius - 1),
        child: canDragRotate
            ? MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: GestureDetector(
                  key: CharacterPreviewStage.dragRotateKey,
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: _handleDragStart,
                  onHorizontalDragUpdate: _handleDragUpdate,
                  onHorizontalDragEnd: _handleDragReset,
                  onHorizontalDragCancel: _handleDragReset,
                  child: stageStack,
                ),
              )
            : stageStack,
      ),
    );
  }
}

class _StageTurnButton extends StatelessWidget {
  const _StageTurnButton({
    super.key,
    required this.semanticLabel,
    required this.flipIcon,
    required this.onPressed,
  });

  final String semanticLabel;
  final bool flipIcon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final icon = NocheIcon(
      NocheIcons.replay,
      size: 22,
      color: NocheColors.text,
    );
    return Pressable(
      disc: true,
      semanticLabel: semanticLabel,
      onPressed: onPressed,
      builder: (context, _) => Container(
        width: NocheSize.touch,
        height: NocheSize.touch,
        alignment: AlignmentDirectional.center,
        decoration: BoxDecoration(
          color: NocheColors.panel,
          shape: BoxShape.circle,
          border: Border.all(color: NocheColors.line, width: 1),
        ),
        child: flipIcon ? Transform.flip(flipX: true, child: icon) : icon,
      ),
    );
  }
}
