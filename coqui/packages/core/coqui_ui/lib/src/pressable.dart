/// The tap behaviour every button of the old app shares: a hand cursor on the
/// web, and a pressed state that lasts while the finger is down (`:active`).
library;

import 'package:coqui_ui/src/noche_motion.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/rendering.dart' show ColorFilterLayer, RenderProxyBox;
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

/// Wraps [builder] in a tap target. [builder] gets `true` while the finger is
/// down. With a null [onPressed] it is disabled: it reports a disabled button to
/// accessibility and ignores taps.
///
/// An enabled target is in the Tab order, Enter, numpad Enter and Space press
/// it, a 2 px [NocheColors.next] ring shows over its child while it has the
/// focus, and a 1 px [NocheColors.label] rim shows while a pointer is over it
/// (the ring wins). The ring is a circle when [disc], else a rounded box of
/// [rimRadius], [rimInset] in from the edge, drawn inside the box: it never
/// changes the size. A disabled target is none of this.
///
/// Picture-bearing targets can dim without scaling (`scaleOnPress: false`), and
/// a descendant such as `PixelView` can disable press scaling to preserve
/// whole-number pixel rendering by attaching to [PressScaleLock].
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onPressed,
    required this.builder,
    this.semanticLabel,
    this.semanticsButton = true,
    this.selected,
    this.disc = false,
    this.scaleOnPress = true,
    this.rimRadius = const BorderRadius.all(
      Radius.circular(NocheSize.tileRadius),
    ),
    this.rimInset = 0,
  });

  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, bool pressed) builder;

  /// What a screen reader says (the old buttons carry `aria-label`).
  final String? semanticLabel;
  final bool semanticsButton;

  /// `aria-pressed` of a toggle (the "Aa" text size button). Null: not a toggle.
  final bool? selected;

  /// Whether this is a round disc target (uses `pressScaleDisc` instead of
  /// `pressScale`).
  final bool disc;

  /// Whether pressing scales the target. Set to `false` for picture-bearing
  /// targets that should only dim without fractional scaling.
  final bool scaleOnPress;

  /// The corners of the focus ring and hover rim when [disc] is false.
  final BorderRadiusGeometry rimRadius;

  /// How far the focus ring and hover rim sit in from the edge of the target,
  /// so they can lie on a drawn disc inside a bigger touch box.
  final double rimInset;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable>
    with SingleTickerProviderStateMixin {
  final FocusNode _focusNode = FocusNode(debugLabel: 'Pressable');
  bool _hovered = false;
  bool _down = false;
  int _pixelViewCount = 0;
  late final AnimationController _controller = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_highlightModeChanged);
  }

  void _highlightModeChanged(FocusHighlightMode mode) {
    if (mounted) setState(() {});
  }

  static bool get _traditional =>
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  /// Enter, numpad Enter and Space press a target that has the focus itself.
  /// A key typed in a focused descendant (a text field) is never taken.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        widget.onPressed == null ||
        !_focusNode.hasPrimaryFocus ||
        // Out of focus for good (an ExcludeFocus above it) but not yet told so.
        !_focusNode.canRequestFocus) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter &&
        key != LogicalKeyboardKey.space) {
      return KeyEventResult.ignored;
    }
    widget.onPressed!();
    return KeyEventResult.handled;
  }

  void _addPixelView() => _pixelViewCount++;

  void _removePixelView() {
    if (_pixelViewCount > 0) _pixelViewCount--;
  }

  void _set(bool v) {
    if (v && widget.onPressed == null) return;
    if (_down == v || !mounted) return;
    setState(() => _down = v);
    final motion = NocheMotion.of(context);
    if (v) {
      _controller.animateTo(1.0, duration: motion.press, curve: motion.enter);
    } else {
      _controller.animateTo(
        0.0,
        duration: motion.pressBack,
        curve: motion.enter,
      );
    }
  }

  @override
  void didUpdateWidget(Pressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onPressed == null && (_down || _controller.value > 0)) {
      _down = false;
      _controller.value = 0.0;
    }
    if (widget.onPressed == null && _hovered) _hovered = false;
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_highlightModeChanged);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final motion = NocheMotion.of(context);
    final targetScale = widget.disc ? motion.pressScaleDisc : motion.pressScale;
    return Semantics(
      button: widget.semanticsButton,
      enabled: enabled,
      label: widget.semanticLabel,
      toggled: widget.selected,
      onTap: widget.onPressed,
      // What Focus puts in its semantics, only while enabled, so a disabled
      // target reads exactly as it did before it could take focus.
      focusable: enabled ? true : null,
      focused: enabled ? _focusNode.hasPrimaryFocus : null,
      onFocus: enabled && defaultTargetPlatform != TargetPlatform.iOS
          ? _focusNode.requestFocus
          : null,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) {
          if (enabled && mounted) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered && mounted) setState(() => _hovered = false);
        },
        child: Focus(
          focusNode: _focusNode,
          canRequestFocus: enabled,
          skipTraversal: !enabled,
          includeSemantics: false,
          onFocusChange: (_) {
            if (mounted) setState(() {});
          },
          onKeyEvent: _onKey,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => _set(true) : null,
            onTapUp: enabled ? (_) => _set(false) : null,
            onTapCancel: enabled ? () => _set(false) : null,
            onTap: widget.onPressed,
            child: ExcludeSemantics(
              excluding: widget.semanticLabel != null,
              child: AnimatedBuilder(
                animation: _controller,
                child: PressScaleLock(
                  owner: this,
                  onAttach: _addPixelView,
                  onDetach: _removePixelView,
                  parent: PressScaleLock.maybeOf(context),
                  child: widget.builder(context, _down && enabled),
                ),
                builder: (context, child) {
                  final allowScale =
                      widget.scaleOnPress && _pixelViewCount == 0;
                  final effectiveTargetScale = allowScale ? targetScale : 1.0;
                  final t = _controller.value;
                  final scale = 1.0 + (effectiveTargetScale - 1.0) * t;
                  final brightness = 1.0 - motion.pressDim * t;
                  return Transform.scale(
                    scale: scale,
                    child: _DimFilter(
                      brightness: brightness,
                      child: CustomPaint(
                        foregroundPainter: _RimPainter(
                          focused:
                              enabled &&
                              _traditional &&
                              _focusNode.hasPrimaryFocus,
                          hovered: enabled && _traditional && _hovered,
                          disc: widget.disc,
                          radius: widget.rimRadius,
                          inset: widget.rimInset,
                          textDirection: Directionality.maybeOf(context),
                        ),
                        child: child,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The focus ring and hover rim of a [Pressable], drawn over its child. It
/// paints nothing at rest and takes no touch.
class _RimPainter extends CustomPainter {
  const _RimPainter({
    required this.focused,
    required this.hovered,
    required this.disc,
    required this.radius,
    required this.inset,
    required this.textDirection,
  });

  final bool focused;
  final bool hovered;
  final bool disc;
  final BorderRadiusGeometry radius;
  final double inset;
  final TextDirection? textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    if (!focused && !hovered) return;
    final side = focused
        ? const BorderSide(color: NocheColors.next, width: 2)
        : const BorderSide(color: NocheColors.label);
    final ShapeBorder shape = disc
        ? CircleBorder(side: side)
        : RoundedRectangleBorder(borderRadius: radius, side: side);
    shape.paint(
      canvas,
      (Offset.zero & size).deflate(inset),
      textDirection: textDirection,
    );
    if (focused) _keyline(canvas, (Offset.zero & size).deflate(inset));
  }

  /// A 1 px [NocheColors.ground] line just inside the 2 px ring, so the ring
  /// reads on a fill of its own colour.
  void _keyline(Canvas canvas, Rect box) {
    const double ring = 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = NocheColors.ground;
    // The line's middle is 0.5 px inside the ring's inner edge.
    final inner = box.deflate(ring + 0.5);
    if (inner.width <= 0 || inner.height <= 0) return;
    if (disc) {
      canvas.drawCircle(inner.center, inner.shortestSide / 2, paint);
      return;
    }
    final r = radius.resolve(textDirection ?? TextDirection.ltr);
    Radius shrink(Radius v) => Radius.elliptical(
      (v.x - ring - 0.5).clamp(0, double.infinity),
      (v.y - ring - 0.5).clamp(0, double.infinity),
    );
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        inner,
        topLeft: shrink(r.topLeft),
        topRight: shrink(r.topRight),
        bottomLeft: shrink(r.bottomLeft),
        bottomRight: shrink(r.bottomRight),
      ),
      paint,
    );
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.focused != focused ||
      old.hovered != hovered ||
      old.disc != disc ||
      old.radius != radius ||
      old.inset != inset ||
      old.textDirection != textDirection;
}

/// The scope every [Pressable] puts over its child. Descendants that must keep
/// whole-number pixel scaling (such as `PixelView`) attach to it to stop the
/// press scale of that target and of every [Pressable] around it; the target
/// still dims. A descendant calls [detach] once for each [attach], when it
/// leaves the scope.
class PressScaleLock extends InheritedWidget {
  const PressScaleLock({
    super.key,
    required this.owner,
    required this.onAttach,
    required this.onDetach,
    required this.parent,
    required super.child,
  });

  /// The state of the [Pressable] that made this scope: a descendant compares it
  /// to know whether it has moved to another target.
  final Object owner;

  final VoidCallback onAttach;
  final VoidCallback onDetach;

  /// The scope of the [Pressable] around this one, if any.
  final PressScaleLock? parent;

  /// Stops the press scale of this target and of every one around it.
  void attach() {
    onAttach();
    parent?.attach();
  }

  /// Takes back one [attach].
  void detach() {
    onDetach();
    parent?.detach();
  }

  /// The nearest scope above [context]. It makes no dependency on it.
  static PressScaleLock? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PressScaleLock>();

  @override
  bool updateShouldNotify(PressScaleLock oldWidget) => false;
}

/// Permanent render wrapper that applies a brightness [ColorFilterLayer] only
/// when [brightness] < 1.0, keeping the child element subtree intact and
/// avoiding any saveLayer overhead at rest.
class _DimFilter extends SingleChildRenderObjectWidget {
  const _DimFilter({required this.brightness, super.child});

  final double brightness;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDimFilter(brightness);

  @override
  void updateRenderObject(BuildContext context, _RenderDimFilter renderObject) {
    renderObject.brightness = brightness;
  }
}

class _RenderDimFilter extends RenderProxyBox {
  _RenderDimFilter(this._brightness);

  double _brightness;
  double get brightness => _brightness;

  set brightness(double value) {
    if (_brightness == value) return;
    final wasCompositing = _brightness < 1.0;
    _brightness = value;
    if (wasCompositing != (_brightness < 1.0)) {
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _brightness < 1.0;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_brightness >= 1.0) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    final b = _brightness;
    layer = context.pushColorFilter(
      offset,
      ColorFilter.matrix(<double>[
        b,
        0,
        0,
        0,
        0,
        0,
        b,
        0,
        0,
        0,
        0,
        0,
        b,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ]),
      super.paint,
      oldLayer: layer as ColorFilterLayer?,
    );
  }
}
