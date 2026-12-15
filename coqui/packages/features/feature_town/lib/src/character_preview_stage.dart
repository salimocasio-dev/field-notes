import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_compositor.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_sprite.dart' show premultiplyRgbaBytes;
import 'package:feature_town/src/wording.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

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

/// Live GPU-rendered Character Creator stage supporting both HD 144×192
/// 8-direction packs and 48×64 4-direction packs.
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
    this.height = 264.0,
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
  static const Key loadingPlaceholderKey = Key(
    'character_preview_loading_placeholder',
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
  final double height;
  final ValueChanged<Uint32List>? onFrameRendered;

  @override
  State<CharacterPreviewStage> createState() => CharacterPreviewStageState();
}

class CharacterPreviewStageState extends State<CharacterPreviewStage>
    with SingleTickerProviderStateMixin {
  static const double _dragTurnThresholdPx = 36.0;

  Uint32List _pixels = Uint32List(0);
  ui.Image? _gpuImage;
  int _decodeGen = 0;
  bool _inLifecycle = false;
  late final Ticker _ticker;
  int _lastFrameIndex = -1;
  bool _hasRendered = false;
  double _dragAccumX = 0.0;

  /// Current composited `0xAABBGGRR` buffer for inspection in tests.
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
      _inLifecycle = true;
      try {
        _renderFrame(elapsedMicros: 0, force: true);
      } finally {
        _inLifecycle = false;
      }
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
        _lastFrameIndex = -1;
        if (_ticker.isActive) {
          _ticker.stop();
        }
      }
      _inLifecycle = true;
      try {
        _renderFrame(elapsedMicros: 0, force: true);
      } finally {
        _inLifecycle = false;
      }
      _syncTicker();
    }
  }

  @override
  void dispose() {
    _decodeGen++;
    _ticker.dispose();
    _gpuImage?.dispose();
    _gpuImage = null;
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
    _renderFrame(elapsedMicros: elapsed.inMicroseconds, force: false);
  }

  void _renderFrame({required int elapsedMicros, required bool force}) {
    final pack = widget.spritePack;
    if (pack == null) {
      _decodeGen++;
      _pixels = Uint32List(0);
      _hasRendered = false;
      _lastFrameIndex = -1;
      final prev = _gpuImage;
      if (prev != null) {
        if (_inLifecycle) {
          _gpuImage = null;
        } else {
          setState(() => _gpuImage = null);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          prev.dispose();
        });
      }
      return;
    }

    final appearance = CreatorCatalog.normalizeAppearance(widget.appearance);
    final bodyAsset = pack.bodies.isEmpty
        ? null
        : (pack.bodies[appearance.bodyId] ?? pack.bodies.values.first);
    final int frameCount =
        bodyAsset?.frameCountFor(widget.pose) ??
        (widget.pose == CreatorPose.walk ? 6 : 2);
    final double durationMs =
        bodyAsset?.frameDurationMsFor(widget.pose) ??
        (widget.pose == CreatorPose.walk ? 100.0 : 250.0);
    final int rawMicros = (durationMs * 1000.0).round();
    final int frameStepMicros = rawMicros < 1000 ? 1000 : rawMicros;
    final bool holdStill =
        _effectiveReduceMotion && widget.pose == CreatorPose.idle;
    final int frameIndex = holdStill
        ? 0
        : (elapsedMicros ~/ frameStepMicros) % frameCount;

    if (!force && _hasRendered && frameIndex == _lastFrameIndex) return;
    _lastFrameIndex = frameIndex;
    _hasRendered = true;

    final w = pack.cellWidth;
    final h = pack.cellHeight;
    final pixelCount = w * h;
    if (_pixels.length != pixelCount) {
      _pixels = Uint32List(pixelCount);
    }

    if (pack.isAngled) {
      CharacterCompositor.compose8(
        pack: pack,
        rawAppearance: widget.appearance,
        direction: CharacterDirection8.fromCardinal(widget.direction),
        pose: widget.pose,
        frameIndex: frameIndex,
        out: _pixels,
      );
    } else {
      CharacterCompositor.compose(
        pack: pack,
        rawAppearance: widget.appearance,
        direction: widget.direction,
        pose: widget.pose,
        frameIndex: frameIndex,
        out: _pixels,
      );
    }

    _decodeGpuImage(w, h);
    widget.onFrameRendered?.call(_pixels);
  }

  void _decodeGpuImage(int width, int height) {
    if (width <= 0 || height <= 0 || _pixels.length < width * height) return;
    final gen = ++_decodeGen;
    final bytes = premultiplyRgbaBytes(_pixels, width, height);
    ui.decodeImageFromPixels(bytes, width, height, ui.PixelFormat.rgba8888, (
      ui.Image img,
    ) {
      if (!mounted || gen != _decodeGen) {
        img.dispose();
        return;
      }
      final prev = _gpuImage;
      if (_inLifecycle) {
        _gpuImage = img;
      } else {
        setState(() => _gpuImage = img);
      }
      if (prev != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          prev.dispose();
        });
      }
    });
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

    final extraH = widget.height - 264.0;
    final spriteTop = extraH * 0.45 + 10.0;
    final turnButtonTop = extraH * 0.45 + 84.0;

    final stageStack = Stack(
      children: [
        PositionedDirectional(
          top: widget.height - 69,
          start: 87,
          end: 87,
          height: 1,
          child: const ExcludeSemantics(
            child: CustomPaint(
              painter: _StageGroundPainter(color: NocheColors.lessonLine),
            ),
          ),
        ),
        PositionedDirectional(
          top: spriteTop,
          start: 0,
          end: 0,
          child: Center(
            child: SizedBox(
              width: 144,
              height: 192,
              child: Semantics(
                image: true,
                label: semanticSummary,
                child: _gpuImage == null
                    ? Container(
                        key: CharacterPreviewStage.loadingPlaceholderKey,
                        alignment: AlignmentDirectional.center,
                        decoration: BoxDecoration(
                          color: NocheColors.panel,
                          border: Border.all(color: NocheColors.line, width: 1),
                          borderRadius: BorderRadius.circular(
                            NocheSize.cardRadius,
                          ),
                        ),
                        child: NocheIcon(
                          NocheIcons.me,
                          size: 42,
                          color: NocheColors.label,
                        ),
                      )
                    : RawImage(
                        image: _gpuImage,
                        width: 144,
                        height: 192,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                        isAntiAlias: true,
                      ),
              ),
            ),
          ),
        ),
        if (widget.showControls) ...[
          PositionedDirectional(
            start: 24,
            top: turnButtonTop,
            child: _StageTurnButton(
              key: CharacterPreviewStage.turnLeftKey,
              semanticLabel: TownWording.turnLeft,
              flipIcon: false,
              onPressed: widget.onTurnLeft,
            ),
          ),
          PositionedDirectional(
            end: 24,
            top: turnButtonTop,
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
      height: widget.height,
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
